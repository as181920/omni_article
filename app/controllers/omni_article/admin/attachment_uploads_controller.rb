module OmniArticle
  class Admin::AttachmentUploadsController < Admin::BaseController
    def create
      authorize [:omni_article, :admin, Article], :upload_document?
      upload = AttachmentUpload.new(file: params[:file])
      @blob = upload.attach_to(UserAuthService.article_owner(current_user))
      if @blob
        render :create, formats: [:json], status: :created
      else
        @error = upload.errors.first
        render :invalid, formats: [:json], status: :unprocessable_content
      end
    end
  end
end
