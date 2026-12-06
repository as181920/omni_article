require "test_helper"
require "zip"

class ArticleAttachmentUploadsTest < ActionDispatch::IntegrationTest
  setup do
    @user = tenant_auth_users(:one)
    @tenant = @user.tenant
  end

  test "the new and edit article forms enable document uploads" do
    sign_in_as @user
    [omni_article.new_admin_article_path, omni_article.edit_admin_article_path(omni_article_articles(:one))].each do |path|
      get path

      assert_select "form[data-form-file-upload-url-value=?]", omni_article.admin_attachment_uploads_path do |forms|
        assert_includes JSON.parse(forms.first["data-form-document-types-value"]).flat_map { |item| item["extensions"] }, "pdf"
      end
    end
  end

  test "a merchant uploads a document before an article exists and the download stays valid" do
    sign_in_as @user
    assert_difference -> { @tenant.omni_article_documents.count }, 1 do
      post omni_article.admin_attachment_uploads_path, params: { file: pdf }
    end
    assert_response :created
    url = response.parsed_body.fetch("location")
    travel 1.year do
      get url

      assert_downloaded_pdf
    end
  end

  test "an organization editor can upload without an article ID and cannot choose another owner" do
    organization = omni_article_articles(:two).owner
    editor = organization.users.create!(name: "document_editor", password: "password")
    editor.add_role(:editor, organization)
    editor.roles.on(organization).find_by!(name: :editor).add_permission("cms:write")
    headers = { "Authorization" => "PlainUserToken #{editor.auth_token}" }

    assert_no_difference -> { @tenant.omni_article_documents.count } do
      assert_difference -> { organization.omni_article_documents.count }, 1 do
        post omni_article.admin_attachment_uploads_path, params: { file: pdf, tenant_id: @tenant.id }, headers:
      end
    end
    assert_response :created
  end

  test "uploads require a signed-in tenant or organization" do
    post omni_article.admin_attachment_uploads_path, params: { file: pdf }

    assert_response :unauthorized

    sign_in_as user_auth_users(:one)
    post omni_article.admin_attachment_uploads_path, params: { file: pdf }

    assert_response :forbidden
  end

  test "a read-only employee cannot upload documents" do
    reader = @tenant.users.create!(name: "cms_document_reader", state: :active, password: "password")
    reader.add_role(:reader, @tenant)
    reader.roles.on(@tenant).find_by!(name: :reader).add_permission("cms:read")
    assert_no_difference "ActiveStorage::Attachment.count" do
      post omni_article.admin_attachment_uploads_path, params: { file: pdf }, headers: { "Authorization" => "PlainUserToken #{reader.auth_token}" }
    end
    assert_response :forbidden
  end

  test "archives and Office Open XML documents keep their download types" do
    sign_in_as @user
    { "zip" => "notes.txt", "docx" => "word/document.xml", "xlsx" => "xl/workbook.xml", "pptx" => "ppt/presentation.xml" }.each do |ext, entry|
      entries = ext == "zip" ? [entry] : ["[Content_Types].xml", entry]
      bytes = zip_bytes(*entries)
      upload = archive_upload(bytes, ext)

      post omni_article.admin_attachment_uploads_path, params: { file: upload }

      assert_response :created
      blob = @tenant.omni_article_documents.blobs.find_by!(filename: "manual.#{ext}")

      assert_equal Marcel::MimeType.for(extension: ext), blob.content_type
      assert_equal bytes, blob.download
    end
  end

  test "ordinary ZIP archives cannot be uploaded with an Office extension" do
    sign_in_as @user
    bytes = zip_bytes("notes.txt")

    %w[docx xlsx pptx].each { |ext| assert_invalid_upload archive_upload(bytes, ext), :unsupported }
  end

  test "incomplete and mismatched Office packages are rejected before storage" do
    sign_in_as @user

    assert_invalid_upload archive_upload(zip_bytes("[Content_Types].xml", "xl/workbook.xml"), "docx"), :unsupported
    assert_invalid_upload archive_upload(zip_bytes("word/document.xml"), "docx"), :unsupported
    assert_invalid_upload archive_upload(zip_bytes("ppt/presentation.xml").first(32), "pptx"), :unsupported
  end

  test "a missing file, unsupported extension or mismatched contents gets a validation error" do
    sign_in_as @user

    assert_invalid_upload nil, :missing
    assert_invalid_upload pdf(filename: "example.txt"), :unsupported
    assert_invalid_upload pdf(contents: "A plain text file."), :unsupported
  end

  test "a file exceeding the maximum size is rejected before storage" do
    sign_in_as @user

    assert_invalid_upload pdf(contents: "a" * (OmniArticle::AttachmentUpload::MAX_SIZE + 1)), :too_large
  end

  private

    def zip_bytes(*entries)
      Zip::OutputStream.write_buffer do |zip|
        entries.each do |entry|
          zip.put_next_entry(entry)
          zip.write("document contents")
        end
      end.string
    end

    def archive_upload(bytes, extension)
      Rack::Test::UploadedFile.new(StringIO.new(bytes), "application/octet-stream", original_filename: "manual.#{extension}")
    end

    def pdf(contents: "%PDF-1.7\nTechnical data\n%%EOF", filename: "catalog.pdf")
      Rack::Test::UploadedFile.new(StringIO.new(contents), "application/pdf", original_filename: filename)
    end

    def assert_invalid_upload(file, reason)
      assert_no_difference "ActiveStorage::Blob.count" do
        post omni_article.admin_attachment_uploads_path, params: { file: }
      end
      assert_response :unprocessable_content
      assert_equal "omni_article.attachment_upload.#{reason}", response.parsed_body.dig("error", "code")
      assert_predicate response.parsed_body.dig("error", "message"), :present?
    end

    def assert_downloaded_pdf
      assert_response :ok
      assert_match(/attachment;.*catalog\.pdf/, response.headers.fetch("Content-Disposition"))
      assert_equal "%PDF-1.7\nTechnical data\n%%EOF", response.body
    end
end
