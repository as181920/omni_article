require "zip"

module OmniArticle
  class AttachmentUpload
    include ActiveModel::Model

    MAX_SIZE = 25.megabytes
    OFFICE_MAIN_PARTS = { "docx" => "word/document.xml", "xlsx" => "xl/workbook.xml", "pptx" => "ppt/presentation.xml" }.freeze
    CONTENT_TYPES = (%w[pdf zip] + OFFICE_MAIN_PARTS.keys).index_with { |extension| Marcel::MimeType.for(extension:) }.freeze

    attr_accessor :file

    validate :check_file

    def self.document_types
      CONTENT_TYPES.map { |extension, mime| { mimeType: mime, extensions: [extension] } }
    end

    def attach_to(owner)
      return unless valid?

      blob = ActiveStorage::Blob.create_and_upload!(io: file.tempfile, filename: file.original_filename, content_type:, identify: false)
      owner.omni_article_documents_attachments.create!(blob:)
      blob
    rescue ActiveRecord::ActiveRecordError
      blob&.purge_later
      raise
    end

    private

      def check_file
        if !file.is_a?(ActionDispatch::Http::UploadedFile) || file.size.zero?
          errors.add(:base, :missing)
        elsif file.size > MAX_SIZE
          errors.add(:base, :too_large)
        elsif !supported_document?
          errors.add(:base, :unsupported)
        end
      end

      def content_type
        CONTENT_TYPES[extension]
      end

      def extension
        File.extname(file.original_filename.to_s).delete_prefix(".").downcase
      end

      def supported_document?
        detected = Marcel::MimeType.for(file.tempfile)
        return false unless content_type && detected != Marcel::MimeType::BINARY && Marcel::Magic.child?(content_type, detected)

        main_part = OFFICE_MAIN_PARTS[extension]
        main_part.nil? || office_package?(main_part)
      end

      def office_package?(main_part)
        Zip::File.open(file.tempfile.path) do |archive|
          archive.find_entry("[Content_Types].xml")&.file? && archive.find_entry(main_part)&.file?
        end
      rescue Zip::Error
        false
      end
  end
end
