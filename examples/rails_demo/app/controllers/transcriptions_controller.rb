class TranscriptionsController < ApplicationController
  def index
    @transcription = Transcription.new
    @transcriptions = Transcription.order(created_at: :desc).limit(20).with_attached_audio
  end

  def show
    @transcription = Transcription.find(params[:id])
  end

  def create
    @transcription = Transcription.new(params.expect(transcription: [ :audio, :speakers ]))
    if @transcription.save
      TranscribeJob.perform_later(@transcription)
      redirect_to @transcription
    else
      @transcriptions = Transcription.order(created_at: :desc).limit(20)
      render :index, status: :unprocessable_content
    end
  end
end
