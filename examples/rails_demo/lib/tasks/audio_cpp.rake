namespace :audio_cpp do
  namespace :models do
    desc "Download the demo's GGUF models (pinned revision, SHA-256 checked) into storage/models or AUDIO_CPP_MODELS_DIR"
    task fetch: :environment do
      require "audio_cpp/models"
      ids = ENV["MODELS"]&.split(",") || Speech::MODEL_IDS
      ids.each do |id|
        spec = AudioCpp::Models.spec(id)
        print "#{id}: #{spec.repo}@#{spec.revision[0, 7]} #{spec.file_name} "
        shown = nil
        progress = lambda do |done, total|
          step = done * 10 / total
          next if step == shown

          shown = step
          print "#{step * 10}% "
        end
        path = AudioCpp::Models.fetch(id, dir: Speech.models_dir, progress: progress)
        puts "ok -> #{path}"
      end
    end
  end
end
