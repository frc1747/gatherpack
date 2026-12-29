# The 3D print queue. Drawn whether or not the feature is on; every print
# queue controller turns requests away while feature_print_queue is off.
namespace :print_queue do
  resources :requests do
    member do
      post :submit
      post :resubmit
      post :cancel
      post :decline
      post :ask_for_changes
      post :comment
      post :follow
      delete :follow, action: :unfollow
      post :do_first
      post :keep_files
      post :duplicate
      get :download_all
    end
    resources :parts, only: %i[create update destroy] do
      get :size, on: :member
      resources :files, only: :create do
        post :replace, on: :collection
      end
    end
    # A file dropped on the form, which becomes a part of its own.
    resources :files, only: :create
  end
  resources :files, only: %i[show destroy]
  # To print is the index, and taking parts creates prints. The steps take
  # one print, or several at once as ids[].
  resources :prints, only: %i[index create] do
    steps = %i[start printed drop_off give_back expected collect problem]
    member { steps.each { |step| post step } }
    collection { steps.each { |step| post step } }
  end
  resources :printers
  resource :report, only: :show
  resource :settings, only: %i[show update]
end
