json.error do
  json.code "omni_article.attachment_upload.#{@error.type}"
  json.message t("omni_article.attachment_upload.#{@error.type}")
end
