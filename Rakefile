# frozen_string_literal: true

require 'minitest/test_task'

Minitest::TestTask.create do |t|
  t.extra_args << '--color'
  t.extra_args << '--verbose'
  t.extra_args << '--show-skips'
  t.libs = %w[app lib test]
  t.test_globs = ['./test/**/*_test.rb']
  t.framework = 'require "test_helper"'
end
