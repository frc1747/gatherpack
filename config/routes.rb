Rails.application.routes.draw do
  # ---------------------------------------------------------------------------
  # Core (always-on) resources
  # ---------------------------------------------------------------------------
  resources :shortcuts
  resources :announcements
  resources :calendar_notes
  get "family", to: "family#show", as: :family
  get "activity", to: "my_gatherpack/activity#show", as: :activity

  resources :gateways do
    member do
      post "webhook"
    end
  end

  resources :audit_logs, only: %i[index show] do
    post "revert", to: "audit_logs#revert", on: :member
  end

  resources :hooks
  resources :reports do
    get "run", on: :member
  end
  resources :variables

  resources :teams do
    resources :memberships do
      get "candidates", on: :collection
    end
    resources :membership_applications, only: %i[index show update]
    member do
      get :badges if GatherPack::Features.enabled?(:badges)
      get :pages if GatherPack::Features.enabled?(:pages)
      get :events if GatherPack::Features.enabled?(:events)
      get :applications
    end
  end

  resources :team_types
  resources :relationship_types
  resources :person_fields do
    collection do
      get :preview
      post :apply_recommended
    end
    member do
      patch :move
      patch :archive
      patch :restore
    end
  end
  resources :person_field_groups do
    member { patch :move }
  end
  resources :forms do
    collection { get :print_list }
    member do
      post :open
      post :close
      post :archive
      post :duplicate
      get :reminder
      post :remind
      get :results
      get :tally
      get :preview
      get :audience
    end
    resources :questions, controller: "form_questions", except: %i[index show] do
      member { patch :move }
    end
    resources :responses, controller: "form_responses", param: :subject_id, only: %i[show edit update] do
      member do
        post :submit
        post :discard
        post :withdraw
        post :sign
      end
      resources :submissions, controller: "form_submissions", only: %i[show]
    end
    resources :audience_rules, controller: "form_audience_rules", only: %i[create destroy]
    resources :badge_grants, controller: "form_badge_grants", only: %i[create destroy]
  end
  get "people/:person_id/forms", to: "person_forms#show", as: :person_forms

  resources :people do
    resources :memberships, only: %i[index new create destroy] do
      get "candidates", on: :collection
    end
    resources :membership_applications, only: %i[index show create destroy]
    resources :relationships, only: %i[new create destroy] do
      member do
        post "reverse"
      end
    end
    resource :user, only: %i[new create edit update]
    member do
      post "impersonate"
      get "calendar"
      get "statistics"
      get "relationships"
      get "recent_activity"
    end
    collection do
      post "stop_impersonating"
    end
  end

  # Merging people (the controller checks the feature flag)
  resources :person_merges, only: %i[new create]

  resources :settings, only: %i[index] do
    post "update", on: :collection, as: "update"
  end

  if GatherPack::Features.enabled?(:badges)
    resources :badges do
      resources :badge_assignments do
        get "candidates", on: :collection
      end
    end
    resources :badge_types
  end

  if GatherPack::Features.enabled?(:tokens)
    resources :tokens
  end

  if GatherPack::Features.enabled?(:events)
    resources :events do
      resources :checkins, except: %i[index] do
        get "candidates", on: :collection
      end
      member do
        get "arrange"
        get "print"
        get "duplicate"
        patch "field_update", to: "checkins#field_update"
      end
    end
    resources :calendar, only: %i[index] do
      collection do
        post "calendar", to: "calendar#calendar"
        get "calendar", to: "calendar#calendar"
      end
    end
    resources :checkin_fields
    resources :event_types
  end

  # Drawn even while Sign-up Sheets are turned off; the controllers send
  # people away then (SignupsFeature).
  resources :signup_sheets do
    member do
      get :roster
      post :archive
      post :restore
      post :duplicate
    end
    resources :signup_positions, except: %i[index show] do
      resources :signup_position_rules, only: %i[create update destroy]
    end
    resources :signup_sheet_organizers, only: %i[create destroy]
    resources :signup_audience_rules, only: %i[create destroy]
    resources :signup_sheet_events, only: %i[new create edit update destroy] do
      collection { post :create_dates }
    end
    resources :signup_slots, only: %i[index update] do
      collection { patch :update_all }
    end
    resources :signups, only: %i[new create edit update destroy]
    resources :roster_signups, only: %i[new create edit update destroy] do
      member do
        patch :mark
        patch :move
      end
      collection { patch :mark_all_brought }
    end
    resources :signup_messages, only: %i[new create]
  end

  if GatherPack::Features.enabled?(:time_tracking)
    get "time_kiosk", to: "time_kiosk#index"
    post "time_kiosk", to: "time_kiosk#index"
    patch "time_kiosk", to: "time_kiosk#index"
    get "time_kiosk/pair/:code", to: "kiosk_device_pairings#show", as: :kiosk_device_pairing
    post "time_kiosk/pair/:code", to: "kiosk_device_pairings#create"
    resources :kiosk_devices, except: %i[ show destroy ] do
      member do
        patch "revoke"
        post "pair"
      end
    end

    resources :time_clock_periods do
      member do
        get "summary"
      end
    end
    resources :time_clock_punches, except: :show do
      collection do
        get "flagged"
        delete "bulk_destroy"
        patch "update_max_hours"
      end
    end
  end

  # Always drawn; the controllers check the feature (default off).
  resources :commitments do
    post :message, on: :member
    post :duplicate, on: :member
    resources :commitment_sources, only: %i[new create edit update destroy]
    resources :commitment_adjustments, only: %i[new create destroy]
    resources :commitment_organizers, only: %i[create destroy]
  end
  get "people/:person_id/commitments", to: "person_commitments#show", as: :person_commitments

  if GatherPack::Features.enabled?(:ledger)
    resources :ledger_payments, only: %i[new create]
    resources :ledger_transfers, only: %i[new create]
    resources :ledger_entry_links
    resources :ledger_tags
    resources :ledgers do
      resources :ownerships, controller: "ledger_ownerships"
      resources :ledger_entries, except: %i[index] do
        member do
          post "split"
          post "unsplit"
        end
        resources :receipts, only: %i[show], controller: "ledger_entry_receipts"
      end
    end
  end

  if GatherPack::Features.enabled?(:budgets)
    resources :budgets
    resources :budget_periods
  end

  if GatherPack::Features.enabled?(:mailboxes)
    resources :mailboxes do
      resources :mailbox_messages, except: %i[index] do
        resources :attachments, only: %i[show], controller: "mailbox_message_attachments"
      end
    end
  end

  if GatherPack::Features.enabled?(:pages)
    resources :pages
  end

  resources :widgets do
    get :body, on: :member
    get :code, on: :member
  end

  if GatherPack::Features.enabled?(:oauth_provider)
    use_doorkeeper do
      skip_controllers :applications, :authorized_applications
    end

    namespace :api do
      namespace :v1 do
        get "userinfo", to: "user_info#show"
      end
    end

    resources :oauth_applications do
      post :regenerate_secret, on: :member
    end
    resources :authorized_applications, only: %i[index destroy]

    # MCP server (feature_mcp); its controllers answer 404 while the feature is off.
    scope format: false do
      post "mcp", to: "mcp#create", as: :mcp
      match "mcp", to: "mcp#method_not_allowed", via: %i[get delete]
      get "mcp/calls", to: "mcp/calls#index", as: :mcp_calls
      get ".well-known/oauth-protected-resource", to: "mcp/metadata#protected_resource"
      get ".well-known/oauth-protected-resource/mcp", to: "mcp/metadata#protected_resource"
      get ".well-known/oauth-authorization-server", to: "mcp/metadata#authorization_server"
    end
  end

  if GatherPack::Features.enabled?(:qa)
    resources :questions do
      member do
        post :close
        post :reopen
        post :move
      end
      resources :replies, only: %i[create edit update destroy] do
        member do
          post :upvote, controller: "reply_votes"
          delete :unvote, controller: "reply_votes"
        end
      end
    end
  end

  # Feature routes. A feature can register a routes_proc on its Feature, or
  # drop a file in config/routes/ (config/routes/<name>.rb holds the usual
  # routing DSL, without the outer `Rails.application.routes.draw`). Only the
  # app's own routes directories are searched, not those of engines.
  GatherPack::Features.all.select { |f| f.enabled? && f.routes_proc }.each do |feature|
    instance_exec(&feature.routes_proc)
  end

  Rails.application.paths["config/routes"].paths.flat_map { |path| Dir[File.join(path, "*.rb")] }.map { |file| File.basename(file, ".rb") }.uniq.sort.each do |name|
    draw name
  end

  if Settings[:local_signup]
    devise_for :users, controllers: { omniauth_callbacks: "omniauth", registrations: "users/registrations" }
  else
    devise_for :users, controllers: { omniauth_callbacks: "omniauth" }, skip: :registrations
  end

  get "/setup" => "welcome#setup", :as => :setup
  resource :theme, only: [ :show, :edit, :update ], controller: "theme"
  resource :color_mode, only: [ :update ]
  resource :skin_preview, only: [ :create, :destroy ]
  resource :theme_preview, path: "theme/preview", only: [ :show ]
  resource :theme_palette_import, path: "theme/palette_import", only: [ :create ]
  resource :print_style, path: "theme/print_style", only: [ :update ]

  get "share" => "share#show", :as => :share

  get "search" => "search#index", :as => :search
  get "search/combo" => "search#combo", :as => :combo_search

  mount MissionControl::Jobs::Engine, at: "/jobs"

  # Phone notifications
  resource :notifications, only: %i[show update], controller: "notification_settings" do
    post "test", action: :send_test
  end
  resource :push_subscription, only: %i[create destroy] do
    post "sync"
  end
  resources :gateways, only: [] do
    resource :push_keys, only: %i[edit update]
  end

  get "up" => "rails/health#show", :as => :rails_health_check
  get "service-worker" => "rails/pwa#service_worker", :as => :pwa_service_worker
  get "manifest" => "rails/pwa#manifest", :as => :pwa_manifest

  root "welcome#index"
end
