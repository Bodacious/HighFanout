# frozen_string_literal: true

require 'test_helper'
require 'service'

class ServiceTest < ActiveSupport::TestCase
  test '.call delegates to a new instance and calls #call' do
    service_class = Class.new(Service)
    instance = mock('service instance')
    now = Time.current
    result = Service::Result.new(extra: { success?: true })

    service_class.expects(:new).with(:subscription_id, now: now).returns(instance)
    instance.expects(:call).returns(result)

    assert_same result, service_class.call(:subscription_id, now: now)
  end

  test '.call works for subclasses even though #initialize is private on the base class' do
    service_class = Class.new(Service) do
      def call
        self.class::Result.new(extra: { success?: true })
      end
    end

    result = service_class.call

    assert result.extra[:success?]
  end

  test '#call returns a successful result by default' do
    service_class = Class.new(Service)

    result = service_class.send(:new).call

    assert_instance_of Service::Result, result
    assert_predicate result, :success?
  end

  test '#failure includes a copy of accumulated errors' do
    subscription = Object.new

    service_class = Class.new(Service) do
      def add_error(message)
        @errors << message
      end

      def build_failure(subscription)
        send(:failure, subscription)
      end
    end

    service = service_class.send(:new)
    service.add_error('Something went wrong')

    result = service.build_failure(subscription)

    assert_equal ['Something went wrong'], result.errors
  end

  test '#errors returns a defensive copy' do
    service_class = Class.new(Service) do
      def add_error(message)
        @errors << message
      end

      def current_errors
        send(:errors)
      end
    end

    service = service_class.send(:new)
    service.add_error('Original error')

    returned_errors = service.current_errors
    returned_errors << 'Mutated externally'

    assert_equal ['Original error'], service.current_errors
  end

  test '#failure uses the defensive copy returned by #errors' do
    subscription = Object.new

    service_class = Class.new(Service) do
      def add_error(message)
        @errors << message
      end

      def build_failure(subscription)
        send(:failure, subscription)
      end
    end

    service = service_class.send(:new)
    service.add_error('Original error')

    result = service.build_failure(subscription)
    result.errors << 'Mutated result'

    second_result = service.build_failure(subscription)

    assert_equal ['Original error'], second_result.errors
  end
end
