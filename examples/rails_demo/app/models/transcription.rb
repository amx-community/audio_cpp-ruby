class Transcription < ApplicationRecord
  STATUSES = %w[queued processing done failed].freeze

  has_one_attached :audio

  validates :audio, presence: true
  validates :status, inclusion: { in: STATUSES }

  def finished? = status.in?(%w[done failed])

  # Pushes the current state to every open page of this transcription.
  def broadcast_result
    broadcast_replace_to self, target: ActionView::RecordIdentifier.dom_id(self, :result),
      partial: "transcriptions/result", locals: { transcription: self }
  end
end
