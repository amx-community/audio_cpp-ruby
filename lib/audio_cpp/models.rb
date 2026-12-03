# frozen_string_literal: true

require "digest"
require "fileutils"
require "net/http"
require "uri"
require_relative "errors"

module AudioCpp
  # Downloads GGUF files from Hugging Face, pinned to a repository revision and
  # checked against their SHA-256, so what lands on disk is exactly what was
  # tested. Interrupted downloads resume from the `.part` file.
  #
  #   path = AudioCpp::Models.fetch("gigaam-v4", dir: "models")
  #   AudioCpp::Model.load(path)
  #
  # Another revision of a catalog file needs its SHA-256 (the size is then
  # not checked), and any file works through a Spec of your own:
  #
  #   AudioCpp::Models.fetch("gigaam-v4", dir: "models", revision: "<commit>", sha256: "<hex>")
  #   spec = AudioCpp::Models::Spec.new(id: "x", repo: "org/repo", revision: "<commit>",
  #     file: "model.gguf", sha256: "<hex>")   # size: optional
  #   AudioCpp::Models.fetch(spec, dir: "models")
  module Models
    class ChecksumError < Error; end

    class DownloadError < Error; end

    Spec = Struct.new(:id, :family, :repo, :revision, :file, :size, :sha256, :license, keyword_init: true) do
      def url
        "https://huggingface.co/#{repo}/resolve/#{revision}/#{file}"
      end

      def file_name
        File.basename(file)
      end
    end

    # Files these bindings are tested with, at fixed revisions.
    CATALOG = [
      Spec.new(id: "gigaam-v4", family: "gigaam_asr", repo: "amx-community/GigaAM-v4-GGUF",
        revision: "395373afe9eae8f21834bb8f43c3623c9da3c220", file: "gigaam-v4-rnnt-q8_0.gguf",
        size: 270_912_032, sha256: "14ad051b9e61a732aca2b7de8466553a64a6d6749341f2440cc5afa59c4ebe53",
        license: "MIT"),
      Spec.new(id: "gigaam-multilingual-v2", family: "gigaam_asr", repo: "audio-cpp/audio.cpp-gguf",
        revision: "6ce7ba8b319aa35d385a9481d69fc03de14ac72f",
        file: "GigaAM-ASR-GGUF/gigaam-multilingual-v2-rnnt-q8_0.gguf",
        size: 867_834_368, sha256: "8f51325379f1a82eb6b96af1c21e3e9ab1b93177ab95d7dd5e5d6af382ac9d3f",
        license: "MIT"),
      Spec.new(id: "nemotron-3-diarization", family: "nemotron_3_diar", repo: "audio-cpp/Nemotron-3-Diarization-GGUF",
        revision: "647d39feaa0e91dca5ce355a95403837b76dff56", file: "nemotron-3-diarization-q8_0.gguf",
        size: 106_675_136, sha256: "9a737455bd10123bcf1e036d9a0b07b6e8c42e7d0dd1a5ee4141dc386db46d0b",
        license: "OpenMDW-1.1"),
      Spec.new(id: "gigaedge-tts", family: "gigaedge_tts", repo: "amx-community/GigaEdge-TTS-GGUF",
        revision: "77a0cda3c61825fd146e2903a2590476188381ff", file: "gigaedge-tts-f16.gguf",
        size: 207_949_472, sha256: "0017363fcf5738574f1f7e65e96d599868820d344387a235f60c58184181d770",
        license: "MIT")
    ].freeze

    MAX_REDIRECTS = 5
    CHUNK = 1 << 20

    module_function

    def catalog
      CATALOG
    end

    # The catalog entry for `id` (or the Spec itself); raises KeyError for an
    # unknown id. `revision:` and `sha256:` override the pinned ones; a new
    # revision needs its SHA-256, and drops the size check unless `size:` is
    # given too.
    def spec(id, revision: nil, sha256: nil, size: nil)
      base = id.is_a?(Spec) ? id : CATALOG.find { |spec| spec.id == id.to_s }
      raise KeyError, "unknown model #{id.inspect}; known: #{CATALOG.map(&:id).join(", ")}" unless base
      return base unless revision || sha256 || size
      raise ArgumentError, "a new revision needs its sha256:" if revision && revision != base.revision && !sha256

      changed = base.dup
      changed.revision = revision if revision
      changed.size = (revision || sha256) ? size : size || base.size
      changed.sha256 = sha256 if sha256
      changed
    end

    def path(id, dir:)
      File.join(dir.to_s, spec(id).file_name)
    end

    # True when the file is on disk with the pinned size (the hash is checked
    # when it is downloaded, and again by #verify!). Without a known size, true
    # when the file exists.
    def installed?(id, dir:)
      expected = spec(id).size
      actual = File.size?(path(id, dir: dir))
      expected ? actual == expected : !actual.nil?
    end

    # Raises ChecksumError unless the file has the pinned size (when known)
    # and SHA-256.
    def verify!(id, file)
      spec = spec(id)
      actual_size = File.size?(file).to_i
      if spec.size && actual_size != spec.size
        raise ChecksumError, "#{file}: #{actual_size} bytes, expected #{spec.size}"
      end

      actual = Digest::SHA256.file(file).hexdigest
      raise ChecksumError, "#{file}: SHA-256 #{actual}, expected #{spec.sha256}" unless actual == spec.sha256

      file
    end

    # Downloads `id` (a catalog id or a Spec) into `dir` unless a verified copy
    # is there, and returns its path. `revision:`, `sha256:` and `size:`
    # override the catalog's (see #spec). `progress` is called with
    # `(bytes_done, bytes_total)` while downloading.
    def fetch(id, dir:, revision: nil, sha256: nil, size: nil, progress: nil)
      spec = spec(id, revision: revision, sha256: sha256, size: size)
      target = path(spec, dir: dir)
      return target if installed?(spec, dir: dir) && verified?(spec, target)

      FileUtils.mkdir_p(dir.to_s)
      part = "#{target}.part"
      download(URI(spec.url), part, spec.size, progress)
      begin
        verify!(spec, part)
      rescue ChecksumError
        File.delete(part)
        raise
      end
      File.rename(part, target)
      target
    end

    def verified?(spec, file)
      verify!(spec, file)
      true
    rescue ChecksumError
      false
    end

    def download(uri, part, total, progress, redirects = 0)
      raise DownloadError, "too many redirects for #{uri}" if redirects > MAX_REDIRECTS

      offset = File.size?(part).to_i
      offset = 0 if total && offset > total
      Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: 30, read_timeout: 120) do |http|
        request = Net::HTTP::Get.new(uri)
        request["Range"] = "bytes=#{offset}-" if offset.positive?
        http.request(request) do |response|
          case response
          when Net::HTTPRedirection
            return download(URI.join(uri.to_s, response["location"]), part, total, progress, redirects + 1)
          when Net::HTTPPartialContent
            write_body(response, part, "ab", offset, total || (offset + response.content_length.to_i), progress)
          when Net::HTTPOK then write_body(response, part, "wb", 0, total || response.content_length.to_i, progress)
          when Net::HTTPRangeNotSatisfiable then nil # the .part is already complete
          else raise DownloadError, "GET #{uri}: HTTP #{response.code}"
          end
        end
      end
    end

    def write_body(response, part, mode, done, total, progress)
      File.open(part, mode) do |file|
        response.read_body do |chunk|
          file.write(chunk)
          done += chunk.bytesize
          progress&.call(done, total)
        end
      end
    end

    private_class_method :verified?, :download, :write_body
  end
end
