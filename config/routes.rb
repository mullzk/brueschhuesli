# frozen_string_literal: true

Rails.application.routes.draw do
  root "reservations#index"
  get "reservations/index/" => "reservations#index"
  get "reservations/on_day/:date", controller: "reservations", action: "on_day"
  get "reservations/month/:date", controller: "reservations", action: "month"

  resources "reservations"

  resource :logbook_sidebar, only: %i[show update], path: "logbuch/sidebar"
  resources :log_entries, path: "logbuch", except: %i[new show] do
    resource :completion, only: %i[create destroy], module: :log_entries
  end

  resource :session, only: %i[new create destroy]
  # Keep the old login URL working for existing bookmarks.
  get "login/login", to: redirect("/session/new")
  get "locallogin/:name", to: "local_logins#show", as: :local_login
  post "locallogin/:name", to: "local_logins#create"

  resources :users, except: :show
  resource :account, only: %i[show update] do
    resources :reservations, only: :index, module: :accounts
  end
  resources :passkeys, only: %i[index update destroy]
  resource :password, only: %i[edit update]
  resource :password_reset, only: %i[new create edit update]
  resource :password_advice, only: :show
  resource :passkey_registration, only: %i[new create]
  resource :passkey_session, only: %i[new create]
  resource :passkey_nudge, only: :show
  get "abrechnung/index"
  get "abrechnung/jahresstatistik"
  get "abrechnung/detailliste"
  get "abrechnung/benutzer"

  get "admin" => "admin#index", as: :admin
  post "admin/test_email" => "admin#test_email", as: :admin_test_email

  # For details on the DSL available within this file, see http://guides.rubyonrails.org/routing.html
end
