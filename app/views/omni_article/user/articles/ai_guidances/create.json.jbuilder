json.guidance @result.guidance
json.sources @result.sources do |article|
  json.title article.title.presence || article.uid
  json.source_type "article"
  json.url article_path(article.uid)
end
