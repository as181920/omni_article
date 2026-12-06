module OmniArticle
  module TenantAuthExtension
    extend ActiveSupport::Concern

    included do
      has_many_attached :omni_article_documents
    end
  end
end

TenantAuth::Tenant.include OmniArticle::TenantAuthExtension
