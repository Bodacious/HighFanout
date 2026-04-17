# frozen_string_literal: true

source 'https://rubygems.org'

gem 'activerecord', '~> 8.1'
gem 'activesupport', '~> 8.0', require: false
gem 'rake', '~> 13.4'

group :test do
  gem 'minitest', '~> 6.0', require: false
  gem 'minitest-color', '~> 0.0.1', require: false
  gem 'mocha', '~> 3.1', require: false
end

group :ci do
  gem 'rubocop', '~> 1.86'

  gem 'rubocop-minitest', '~> 0.39.1'

  gem 'rubocop-rake', '~> 0.7.1'
end
