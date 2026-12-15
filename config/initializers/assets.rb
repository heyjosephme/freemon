# Be sure to restart your server when you modify this file.

# Version of your assets, change this if you want to expire all your assets.
Rails.application.config.assets.version = "1.0"

# Add additional assets to the asset load path.
# Rails.application.config.assets.paths << Emoji.images_path

# The web fonts (vendor/assets/fonts, written by `bin/rails fonts:vendor`) are
# served as fonts/<family>.css and fonts/<family>/<slice>.woff2. They are kept
# out of app/assets so that `stylesheet_link_tag :app` doesn't link all three
# families on every page: the layout links what the language needs.
Rails.application.config.assets.paths << Rails.root.join("vendor/assets")
