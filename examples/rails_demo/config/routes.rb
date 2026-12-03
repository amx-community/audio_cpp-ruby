Rails.application.routes.draw do
  root "transcriptions#index"
  resources :transcriptions, only: %i[index show create]
  get "speak", to: "speeches#new", as: :speak
  get "speech", to: "speeches#show", as: :speech
  resources :models, only: :index

  get "up" => "rails/health#show", as: :rails_health_check
end
