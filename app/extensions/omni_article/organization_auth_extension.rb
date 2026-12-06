module OmniArticle
  module OrganizationAuthExtension
    extend ActiveSupport::Concern

    included do
      has_many_attached :omni_article_documents
    end
  end
end

OrganizationAuth::Organization.include OmniArticle::OrganizationAuthExtension
