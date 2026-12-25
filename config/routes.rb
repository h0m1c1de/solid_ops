# frozen_string_literal: true

SolidOps::Engine.routes.draw do
  root to: "dashboard#index"
  get "dashboard", to: "dashboard#index", as: :dashboard
  get "dashboard/jobs", to: "dashboard#jobs", as: :dashboard_jobs
  get "dashboard/cache", to: "dashboard#cache", as: :dashboard_cache
  get "dashboard/cable", to: "dashboard#cable", as: :dashboard_cable

  get "assets/:name", to: "assets#show", as: :asset, constraints: { name: /[a-z0-9.]+/ }, format: false
  get "health", to: "health#show", as: :health

  # Queue management (Solid Queue)
  resources :queues, only: %i[index show], constraints: { id: %r{[^/]+} } do
    member do
      post :pause
      post :resume
    end
  end
  resources :jobs, only: %i[index show destroy] do
    member do
      post :retry
      post :discard
      post :expect
    end
    collection do
      get :running
      get :failed
      get :errors
      post :bulk
      post :retry_all
      post :discard_all
      post :clear_finished
    end
  end
  resources :batches, only: %i[index show]
  resources :recurring_tasks, only: %i[index create destroy], path: "recurring-tasks", constraints: { id: %r{[^/]+} } do
    post :run, on: :member
  end
  resources :processes, only: [:index]

  # Cache management (Solid Cache)
  resources :cache_entries, only: %i[index show destroy], path: "cache" do
    collection do
      post :clear_all
    end
  end

  # Cable management (Solid Cable)
  resources :channels, only: %i[index show], constraints: { id: %r{[^/]+} } do
    collection do
      post :trim
    end
  end

  # Event explorer
  resources :events, only: %i[index show]
end
