# One page per tag at /tags/<slug>/, rendered with _layouts/tag.html.
module Jekyll
  class TagPageGenerator < Generator
    def generate(site)
      site.tags.each_key do |tag|
        page = PageWithoutAFile.new(site, site.source, File.join('tags', Utils.slugify(tag)), 'index.html')
        page.data.merge!('layout' => 'tag', 'tag' => tag, 'title' => "Posts tagged #{tag}")
        site.pages << page
      end
    end
  end
end
