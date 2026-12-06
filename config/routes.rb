OmniArticle::Engine.routes.draw do
  get "welcome/index"
  get "api-docs", to: "api_docs#index", as: :api_docs
  get "api-docs/openapi.json", to: "api_docs#openapi", as: :openapi_spec
  get "api-docs/openapi/*path", to: "api_docs#openapi_file", as: :openapi_spec_file, format: false

  namespace :discovery do
    resources :articles, param: :uid, only: :show
  end

  namespace :admin do
    resources :attachment_uploads, only: :create, defaults: { format: :json }
    namespace :selections do
      resources :articles, param: :uid, only: %i[index show], defaults: { format: :json }
    end

    resource :article_list_entry, only: :show
    resources :articles do
      scope module: :articles do
        resource :entry, only: %i[show]
      end
    end
  end

  namespace :user do
    concern :article_container do
      resources :articles, param: :uid, only: %i[index show], controller: "owner_articles"
    end

    resources :tenants, param: :uid, only: [] do
      resource :article_ai_guidance, path: "articles/ai_guidance", controller: "articles/ai_guidances", only: %i[show create]
      concerns :article_container
    end
    resources :organizations, param: :uid, only: [], concerns: :article_container
    resources :articles, param: :uid, only: %i[show]
  end

  get ":uid", to: "user/articles#show", as: :article

  root "welcome#index"
end
