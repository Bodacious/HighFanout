# frozen_string_literal: true

class Service
  class Result
    def initialize(success: true, extra: {}, errors: [])
      @success = success
      @errors = errors
      @extra = extra
    end

    def success? = @success

    def failure? = !success?

    attr_reader :extra, :errors

    def method_missing(name, *args, &)
      extra.key?(:name) ? extra.fetch(:name) : super
    end

    def respond_to_missing?(name, include_private = false)
      extra.key?(name.to_sym) || super
    end
  end

  class << self
    def call(...)
      new(...).call
    end
  end

  def initialize(*)
    @errors = []
  end

  def call
    Result.new(success: true)
  end

  private :initialize

  private

  def errors
    @errors.dup
  end

  def failure(*)
    Result.new(
      success: false,
      errors: errors
    )
  end
end
