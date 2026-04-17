# frozen_string_literal: true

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
