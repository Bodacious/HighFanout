# frozen_string_literal: true

require 'minitest/autorun'
require 'service'
require 'active_support/core_ext/integer'
require 'active_record'

# lib/collaborators.rb

class Subscription
  def self.includes(*)
    self
  end

  def self.find(*); end
end

module Billing
  class Invoice
    def self.create!(...); end
  end

  class LineItem
    def self.create!(...); end
  end
end

class CustomerMessenger
  def initialize(customer); end

  def send_payment_method_required(subscription:); end

  def send_renewal_receipt(invoice:); end

  def send_payment_failed(subscription:, invoice:, failure_message:); end
end

module Payments
  class ChargeCustomer
    def initialize(customer:, payment_method:, amount_cents:, currency:); end

    def call; end
  end
end

module Entitlements
  class Provisioner
    def initialize(subscription:); end

    def call; end
  end
end

class Analytics
  def self.track(user_id:, event:, properties:); end
end

module Subscriptions
  class ProcessRenewal < Service
    def initialize(subscription_id:, now: Time.current)
      super
      @subscription_id = subscription_id
      @now = now
      @errors = []
    end

    def call
      subscription = Subscription.includes(:customer, :plan, :payment_method).find(subscription_id)
      customer = subscription.customer
      plan = subscription.plan

      unless subscription.active?
        errors << 'Subscription is not active'
        return failure(subscription)
      end

      if subscription.renewal_due_at.nil? || subscription.renewal_due_at > now
        errors << 'Subscription is not due for renewal'
        return failure(subscription)
      end

      amount_cents = plan.price_cents

      invoice = Billing::Invoice.create!(
        customer: customer,
        subscription: subscription,
        status: 'pending',
        issued_at: now,
        total_cents: amount_cents,
        currency: subscription.currency
      )

      Billing::LineItem.create!(
        invoice: invoice,
        description: "#{plan.name} renewal",
        quantity: 1,
        unit_amount_cents: amount_cents,
        total_amount_cents: amount_cents
      )

      payment_method = subscription.payment_method || customer.default_payment_method

      if payment_method.nil?
        invoice.update!(status: 'failed')
        subscription.update!(status: 'past_due')
        CustomerMessenger.new(customer).send_payment_method_required(subscription: subscription)
        errors << 'No payment method available'
        return failure(subscription, invoice: invoice)
      end

      payment = Payments::ChargeCustomer.new(
        customer: customer,
        payment_method: payment_method,
        amount_cents: amount_cents,
        currency: subscription.currency
      ).call

      if payment.success?
        invoice.update!(status: 'paid', paid_at: now)
        subscription.update!(
          status: 'active',
          current_period_started_at: now,
          current_period_ends_at: plan.interval.months.from_now(now),
          renewal_due_at: plan.interval.months.from_now(now),
          last_renewed_at: now
        )

        Entitlements::Provisioner.new(subscription: subscription).call
        CustomerMessenger.new(customer).send_renewal_receipt(invoice: invoice)
        Analytics.track(
          user_id: customer.id,
          event: 'Subscription Renewed',
          properties: { subscription_id: subscription.id, invoice_id: invoice.id }
        )

        Result.new(
          success: true,
          extra: {
            subscription: subscription,
            invoice: invoice,
            payment: payment
          },

          errors: []
        )
      else
        invoice.update!(status: 'failed')
        subscription.update!(status: 'past_due', last_payment_failed_at: now)

        CustomerMessenger.new(customer).send_payment_failed(
          subscription: subscription,
          invoice: invoice,
          failure_message: payment.failure_message
        )

        errors << (payment.failure_message.presence || 'Payment failed')

        Result.new(
          success: false,
          extra: {
            subscription: subscription,
            invoice: invoice,
            payment: payment
          },

          errors: errors
        )
      end
    rescue ActiveRecord::RecordNotFound
      Result.new(
        success: false,
        extra: { subscription: nil,
                 invoice: nil,
                 payment: nil  },
        errors: ['Subscription not found']
      )
    end

    private

    attr_reader :subscription_id, :now, :errors

    def failure(subscription, invoice: nil)
      Result.new(
        success: false,
        extra: {
          subscription: subscription,
          invoice: invoice,
          payment: nil
        },
        errors: errors
      )
    end
  end
end
