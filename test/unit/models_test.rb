# frozen_string_literal: true

require_relative "../test_helper"
require "socket"

class ModelsTest < Minitest::Test
  # Serves one payload over HTTP on localhost, with a redirect at /redirect
  # and Range support.
  class TinyServer
    attr_reader :port, :ranges

    def initialize(payload)
      @payload = payload
      @ranges = []
      @server = TCPServer.new("127.0.0.1", 0)
      @port = @server.addr[1]
      @thread = Thread.new { loop { serve(@server.accept) } }
    end

    def stop
      @thread.kill
      @server.close
    end

    private

    def serve(client)
      request = client.gets.to_s
      headers = {}
      while (line = client.gets) && line != "\r\n"
        key, value = line.split(":", 2)
        headers[key.downcase] = value.strip
      end
      if request.include?("/redirect")
        client.write "HTTP/1.1 302 Found\r\nLocation: /file\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
      else
        start = headers["range"].to_s[/bytes=(\d+)-/, 1].to_i
        @ranges << start
        body = @payload.byteslice(start..)
        status = start.positive? ? "206 Partial Content" : "200 OK"
        client.write "HTTP/1.1 #{status}\r\nContent-Length: #{body.bytesize}\r\nConnection: close\r\n\r\n"
        client.write(body)
      end
    ensure
      client.close
    end
  end

  def payload
    @payload ||= Random.new(1).bytes(300_000)
  end

  def spec_for(server, sha256: Digest::SHA256.hexdigest(payload))
    spec = AudioCpp::Models::Spec.new(id: "test", repo: "x/y", revision: "r", file: "dir/model.gguf",
      size: payload.bytesize, sha256: sha256)
    url = "http://127.0.0.1:#{server.port}/redirect"
    spec.define_singleton_method(:url) { url }
    spec
  end

  def test_catalog_is_pinned
    AudioCpp::Models.catalog.each do |spec|
      assert_match(/\A\h{40}\z/, spec.revision, spec.id)
      assert_match(/\A\h{64}\z/, spec.sha256, spec.id)
      assert_operator spec.size, :>, 1_000_000
      assert_includes spec.url, "/resolve/#{spec.revision}/"
    end
    assert_equal "gigaam-v4-rnnt-q8_0.gguf", AudioCpp::Models.spec("gigaam-v4").file_name
    assert_raises(KeyError) { AudioCpp::Models.spec("nope") }
  end

  def test_fetch_follows_redirects_verifies_and_skips_when_present
    server = TinyServer.new(payload)
    Dir.mktmpdir do |dir|
      spec = spec_for(server)
      seen = []
      path = AudioCpp::Models.fetch(spec, dir: dir, progress: ->(done, total) { seen << [done, total] })
      assert_equal File.join(dir, "model.gguf"), path
      assert_equal payload, File.binread(path)
      assert_equal [payload.bytesize, payload.bytesize], seen.last
      assert AudioCpp::Models.installed?(spec, dir: dir)
      AudioCpp::Models.fetch(spec, dir: dir)
      assert_equal [0], server.ranges
    end
  ensure
    server&.stop
  end

  def test_fetch_resumes_a_partial_download
    server = TinyServer.new(payload)
    Dir.mktmpdir do |dir|
      File.binwrite(File.join(dir, "model.gguf.part"), payload.byteslice(0, 100_000))
      path = AudioCpp::Models.fetch(spec_for(server), dir: dir)
      assert_equal payload, File.binread(path)
      assert_equal [100_000], server.ranges
    end
  ensure
    server&.stop
  end

  def test_overrides
    spec = AudioCpp::Models.spec("gigaam-v4", revision: "a" * 40, sha256: "b" * 64)
    assert_equal "a" * 40, spec.revision
    assert_nil spec.size
    assert_includes spec.url, "/resolve/#{"a" * 40}/"
    assert_equal "395373afe9eae8f21834bb8f43c3623c9da3c220", AudioCpp::Models.spec("gigaam-v4").revision
    assert_raises(ArgumentError) { AudioCpp::Models.spec("gigaam-v4", revision: "c" * 40) }
  end

  def test_fetch_without_a_known_size
    server = TinyServer.new(payload)
    Dir.mktmpdir do |dir|
      spec = spec_for(server)
      spec.size = nil
      path = AudioCpp::Models.fetch(spec, dir: dir)
      assert_equal payload, File.binread(path)
      assert AudioCpp::Models.installed?(spec, dir: dir)
    end
  ensure
    server&.stop
  end

  def test_checksum_mismatch_deletes_the_download
    server = TinyServer.new(payload)
    Dir.mktmpdir do |dir|
      spec = spec_for(server, sha256: "0" * 64)
      assert_raises(AudioCpp::Models::ChecksumError) { AudioCpp::Models.fetch(spec, dir: dir) }
      refute File.exist?(File.join(dir, "model.gguf"))
      refute File.exist?(File.join(dir, "model.gguf.part"))
    end
  ensure
    server&.stop
  end
end
