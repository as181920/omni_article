module OmniArticle
  class Article < ApplicationRecord
    include ::OmniComment::Commentable

    MAX_SEARCH_KEYWORD_LENGTH = 160

    acts_as_taggable_on :tags

    has_one_attached :icon

    belongs_to :owner, polymorphic: true

    validates :content, presence: true

    before_validation :set_initial_attrs, on: :create
    after_save :enqueue_sitemap_expiration
    after_destroy :enqueue_sitemap_expiration

    class << self
      def normalize_search_keyword(value)
        value.strip.first(MAX_SEARCH_KEYWORD_LENGTH) if value.is_a?(String)
      end

      def search_by_keyword(value)
        keyword = normalize_search_keyword(value)
        return order(id: :desc) if keyword.blank?

        pattern = "%#{sanitize_sql_like(keyword)}%"
        title_match = arel_table[:title].matches(pattern)
        where(title_match.or(arel_table[:summary].matches(pattern)))
          .order(Arel::Nodes::Case.new.when(title_match).then(0).else(1), id: :desc)
      end

      def frequent_tag_list_for(owner:, limit: 10)
        return [] if owner.blank?

        where(owner:)
          .joins(:tags)
          .group("tags.name")
          .order(Arel.sql("COUNT(tags.id) DESC"), "tags.name ASC")
          .limit(limit)
          .pluck("tags.name")
      end

      def ransackable_attributes(_auth_object = nil)
        %w[id title summary content owner_type owner_id created_at updated_at]
      end

      def ransackable_associations(_auth_object = nil)
        %w[tags]
      end
    end

    private

      def enqueue_sitemap_expiration
        ExpireSitemapManifestJob.enqueue_for(self)
      end

      def set_initial_attrs
        self.uid ||= SecureRandom.base58
        self.custom_settings ||= {}
      end
  end
end
