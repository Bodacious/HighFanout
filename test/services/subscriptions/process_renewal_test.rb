# frozen_string_literal: true

require 'test_helper'
require 'service'
require 'services/subscriptions/process_renewal'

module Subscriptions
  class ProcessRenewalTest < ActiveSupport::TestCase
    test '.call loads the subscription with the expected eager-loaded associations' do
      relation = mock('subscription relation')
      subscription = mock('subscription')
      customer = mock('customer')
      plan = mock('plan')

      Subscription.expects(:includes).with(:customer, :plan, :payment_method).returns(relation)
      relation.expects(:find).with(123).returns(subscription)

      subscription.stubs(:customer).returns(customer)
      subscription.stubs(:plan).returns(plan)
      subscription.stubs(:active?).returns(false)

      Subscriptions::ProcessRenewal.call(subscription_id: 123, now: Time.current)
    end

    test '#call returns a failed result when the subscription is inactive' do
      subscription = mock('subscription')
      relation = mock('subscription relation')

      Subscription.stubs(:includes).with(:customer, :plan, :payment_method).returns(relation)
      relation.stubs(:find).with(123).returns(subscription)

      subscription.stubs(:customer).returns(mock('customer'))
      subscription.stubs(:plan).returns(mock('plan'))
      subscription.stubs(:active?).returns(false)

      result = Subscriptions::ProcessRenewal.call(subscription_id: 123, now: Time.current)

      refute_predicate result, :success?
    end

    test '#call returns the inactive subscription in the failure result' do
      subscription = mock('subscription')
      relation = mock('subscription relation')

      Subscription.stubs(:includes).with(:customer, :plan, :payment_method).returns(relation)
      relation.stubs(:find).with(123).returns(subscription)

      subscription.stubs(:customer).returns(mock('customer'))
      subscription.stubs(:plan).returns(mock('plan'))
      subscription.stubs(:active?).returns(false)

      result = Subscriptions::ProcessRenewal.call(subscription_id: 123, now: Time.current)

      assert_same subscription, result.extra[:subscription]
    end

    test '#call adds an error when the subscription is inactive' do
      subscription = mock('subscription')
      relation = mock('subscription relation')

      Subscription.stubs(:includes).with(:customer, :plan, :payment_method).returns(relation)
      relation.stubs(:find).with(123).returns(subscription)

      subscription.stubs(:customer).returns(mock('customer'))
      subscription.stubs(:plan).returns(mock('plan'))
      subscription.stubs(:active?).returns(false)

      result = Subscriptions::ProcessRenewal.call(subscription_id: 123, now: Time.current)

      assert_equal ['Subscription is not active'], result.errors
    end

    test '#call returns a failed result when the subscription is not due' do
      now = Time.current
      subscription = mock('subscription')
      relation = mock('subscription relation')

      Subscription.stubs(:includes).with(:customer, :plan, :payment_method).returns(relation)
      relation.stubs(:find).with(123).returns(subscription)

      subscription.stubs(:customer).returns(mock('customer'))
      subscription.stubs(:plan).returns(mock('plan'))
      subscription.stubs(:active?).returns(true)
      subscription.stubs(:renewal_due_at).returns(now + 1.day)

      result = Subscriptions::ProcessRenewal.call(subscription_id: 123, now: now)

      refute_predicate result, :success?
    end

    test '#call adds an error when the subscription is not due' do
      now = Time.current
      subscription = mock('subscription')
      relation = mock('subscription relation')

      Subscription.stubs(:includes).with(:customer, :plan, :payment_method).returns(relation)
      relation.stubs(:find).with(123).returns(subscription)

      subscription.stubs(:customer).returns(mock('customer'))
      subscription.stubs(:plan).returns(mock('plan'))
      subscription.stubs(:active?).returns(true)
      subscription.stubs(:renewal_due_at).returns(now + 1.day)

      result = Subscriptions::ProcessRenewal.call(subscription_id: 123, now: now)

      assert_equal ['Subscription is not due for renewal'], result.errors
    end

    test '#call creates an invoice for the renewal amount' do
      now = Time.current
      subscription = mock('subscription')
      customer = mock('customer')
      plan = mock('plan')
      relation = mock('subscription relation')
      invoice = mock('invoice')

      Subscription.stubs(:includes).with(:customer, :plan, :payment_method).returns(relation)
      relation.stubs(:find).with(123).returns(subscription)

      subscription.stubs(:customer).returns(customer)
      subscription.stubs(:plan).returns(plan)
      subscription.stubs(:active?).returns(true)
      subscription.stubs(:renewal_due_at).returns(now)
      plan.stubs(:price_cents).returns(2_500)
      subscription.stubs(:currency).returns('GBP')

      Billing::Invoice.expects(:create!).with(
        customer: customer,
        subscription: subscription,
        status: 'pending',
        issued_at: now,
        total_cents: 2_500,
        currency: 'GBP'
      ).returns(invoice)

      plan.stubs(:name).returns('Plus')
      Billing::LineItem.stubs(:create!)
      subscription.stubs(:payment_method).returns(nil)
      customer.stubs(:default_payment_method).returns(nil)
      invoice.stubs(:update!)
      subscription.stubs(:update!)
      CustomerMessenger.stubs(:new).returns(mock(send_payment_method_required: nil))

      Subscriptions::ProcessRenewal.call(subscription_id: 123, now: now)
    end

    test '#call creates a renewal line item' do
      now = Time.current
      subscription = mock('subscription')
      customer = mock('customer')
      plan = mock('plan')
      relation = mock('subscription relation')
      invoice = mock('invoice')

      Subscription.stubs(:includes).with(:customer, :plan, :payment_method).returns(relation)
      relation.stubs(:find).with(123).returns(subscription)

      subscription.stubs(:customer).returns(customer)
      subscription.stubs(:plan).returns(plan)
      subscription.stubs(:active?).returns(true)
      subscription.stubs(:renewal_due_at).returns(now)
      plan.stubs(:price_cents).returns(2_500)
      plan.stubs(:name).returns('Plus')
      subscription.stubs(:currency).returns('GBP')

      Billing::Invoice.stubs(:create!).returns(invoice)

      Billing::LineItem.expects(:create!).with(
        invoice: invoice,
        description: 'Plus renewal',
        quantity: 1,
        unit_amount_cents: 2_500,
        total_amount_cents: 2_500
      )

      subscription.stubs(:payment_method).returns(nil)
      customer.stubs(:default_payment_method).returns(nil)
      invoice.stubs(:update!)
      subscription.stubs(:update!)
      CustomerMessenger.stubs(:new).returns(mock(send_payment_method_required: nil))

      Subscriptions::ProcessRenewal.call(subscription_id: 123, now: now)
    end

    test '#call marks the invoice as failed when no payment method is available' do
      now = Time.current
      subscription = mock('subscription')
      customer = mock('customer')
      plan = mock('plan')
      relation = mock('subscription relation')
      invoice = mock('invoice')

      Subscription.stubs(:includes).with(:customer, :plan, :payment_method).returns(relation)
      relation.stubs(:find).with(123).returns(subscription)

      subscription.stubs(:customer).returns(customer)
      subscription.stubs(:plan).returns(plan)
      subscription.stubs(:active?).returns(true)
      subscription.stubs(:renewal_due_at).returns(now)
      plan.stubs(:price_cents).returns(2_500)
      plan.stubs(:name).returns('Plus')
      subscription.stubs(:currency).returns('GBP')

      Billing::Invoice.stubs(:create!).returns(invoice)
      Billing::LineItem.stubs(:create!)

      subscription.stubs(:payment_method).returns(nil)
      customer.stubs(:default_payment_method).returns(nil)

      invoice.expects(:update!).with(status: 'failed')

      subscription.stubs(:update!)
      CustomerMessenger.stubs(:new).returns(mock(send_payment_method_required: nil))

      Subscriptions::ProcessRenewal.call(subscription_id: 123, now: now)
    end

    test '#call marks the subscription as past_due when no payment method is available' do
      now = Time.current
      subscription = mock('subscription')
      customer = mock('customer')
      plan = mock('plan')
      relation = mock('subscription relation')
      invoice = mock('invoice')

      Subscription.stubs(:includes).with(:customer, :plan, :payment_method).returns(relation)
      relation.stubs(:find).with(123).returns(subscription)

      subscription.stubs(:customer).returns(customer)
      subscription.stubs(:plan).returns(plan)
      subscription.stubs(:active?).returns(true)
      subscription.stubs(:renewal_due_at).returns(now)
      plan.stubs(:price_cents).returns(2_500)
      plan.stubs(:name).returns('Plus')
      subscription.stubs(:currency).returns('GBP')

      Billing::Invoice.stubs(:create!).returns(invoice)
      Billing::LineItem.stubs(:create!)

      subscription.stubs(:payment_method).returns(nil)
      customer.stubs(:default_payment_method).returns(nil)

      invoice.stubs(:update!)
      subscription.expects(:update!).with(status: 'past_due')

      CustomerMessenger.stubs(:new).returns(mock(send_payment_method_required: nil))

      Subscriptions::ProcessRenewal.call(subscription_id: 123, now: now)
    end

    test '#call asks CustomerMessenger to send the missing payment method message' do
      now = Time.current
      subscription = mock('subscription')
      customer = mock('customer')
      plan = mock('plan')
      relation = mock('subscription relation')
      invoice = mock('invoice')
      messenger = mock('customer messenger')

      Subscription.stubs(:includes).with(:customer, :plan, :payment_method).returns(relation)
      relation.stubs(:find).with(123).returns(subscription)

      subscription.stubs(:customer).returns(customer)
      subscription.stubs(:plan).returns(plan)
      subscription.stubs(:active?).returns(true)
      subscription.stubs(:renewal_due_at).returns(now)
      plan.stubs(:price_cents).returns(2_500)
      plan.stubs(:name).returns('Plus')
      subscription.stubs(:currency).returns('GBP')

      Billing::Invoice.stubs(:create!).returns(invoice)
      Billing::LineItem.stubs(:create!)

      subscription.stubs(:payment_method).returns(nil)
      customer.stubs(:default_payment_method).returns(nil)

      invoice.stubs(:update!)
      subscription.stubs(:update!)

      CustomerMessenger.expects(:new).with(customer).returns(messenger)
      messenger.expects(:send_payment_method_required).with(subscription: subscription)

      Subscriptions::ProcessRenewal.call(subscription_id: 123, now: now)
    end

    test '#call builds a payment charge with the expected attributes' do
      now = Time.current
      subscription = mock('subscription')
      customer = mock('customer')
      plan = mock('plan')
      relation = mock('subscription relation')
      invoice = mock('invoice')
      payment_method = mock('payment method')
      charge = mock('charge')
      payment = mock('payment')
      interval = mock('interval')
      ends_at = now + 1.month

      Subscription.stubs(:includes).with(:customer, :plan, :payment_method).returns(relation)
      relation.stubs(:find).with(123).returns(subscription)

      subscription.stubs(:customer).returns(customer)
      subscription.stubs(:plan).returns(plan)
      subscription.stubs(:active?).returns(true)
      subscription.stubs(:renewal_due_at).returns(now)
      subscription.stubs(:currency).returns('GBP')
      subscription.stubs(:payment_method).returns(payment_method)
      plan.stubs(:price_cents).returns(2_500)
      plan.stubs(:name).returns('Plus')
      plan.stubs(:interval).returns(interval)

      Billing::Invoice.stubs(:create!).returns(invoice)
      Billing::LineItem.stubs(:create!)

      Payments::ChargeCustomer.expects(:new).with(
        customer: customer,
        payment_method: payment_method,
        amount_cents: 2_500,
        currency: 'GBP'
      ).returns(charge)

      charge.stubs(:call).returns(payment)
      payment.stubs(:success?).returns(true)

      invoice.stubs(:update!)
      interval.stubs(:months).returns(interval)
      interval.stubs(:from_now).with(now).returns(ends_at)
      subscription.stubs(:update!)
      Entitlements::Provisioner.stubs(:new).returns(mock(call: nil))
      CustomerMessenger.stubs(:new).returns(mock(send_renewal_receipt: nil))
      customer.stubs(:id).returns(456)
      subscription.stubs(:id).returns(123)
      invoice.stubs(:id).returns(789)
      Analytics.stubs(:track)

      Subscriptions::ProcessRenewal.call(subscription_id: 123, now: now)
    end

    test '#call returns a successful result when payment succeeds' do
      now = Time.current
      subscription = mock('subscription')
      customer = mock('customer')
      plan = mock('plan')
      relation = mock('subscription relation')
      invoice = mock('invoice')
      payment_method = mock('payment method')
      charge = mock('charge')
      payment = mock('payment')
      interval = mock('interval')
      ends_at = now + 1.month

      Subscription.stubs(:includes).with(:customer, :plan, :payment_method).returns(relation)
      relation.stubs(:find).with(123).returns(subscription)

      subscription.stubs(:customer).returns(customer)
      subscription.stubs(:plan).returns(plan)
      subscription.stubs(:active?).returns(true)
      subscription.stubs(:renewal_due_at).returns(now)
      subscription.stubs(:currency).returns('GBP')
      subscription.stubs(:payment_method).returns(payment_method)
      plan.stubs(:price_cents).returns(2_500)
      plan.stubs(:name).returns('Plus')
      plan.stubs(:interval).returns(interval)

      Billing::Invoice.stubs(:create!).returns(invoice)
      Billing::LineItem.stubs(:create!)
      Payments::ChargeCustomer.stubs(:new).returns(charge)
      charge.stubs(:call).returns(payment)
      payment.stubs(:success?).returns(true)

      invoice.stubs(:update!)
      interval.stubs(:months).returns(interval)
      interval.stubs(:from_now).with(now).returns(ends_at)
      subscription.stubs(:update!)
      Entitlements::Provisioner.stubs(:new).returns(mock(call: nil))
      CustomerMessenger.stubs(:new).returns(mock(send_renewal_receipt: nil))
      customer.stubs(:id).returns(456)
      subscription.stubs(:id).returns(123)
      invoice.stubs(:id).returns(789)
      Analytics.stubs(:track)

      result = Subscriptions::ProcessRenewal.call(subscription_id: 123, now: now)

      assert_predicate result, :success?
    end

    test '#call marks the invoice as paid when payment succeeds' do
      now = Time.current
      subscription = mock('subscription')
      customer = mock('customer')
      plan = mock('plan')
      relation = mock('subscription relation')
      invoice = mock('invoice')
      payment_method = mock('payment method')
      charge = mock('charge')
      payment = mock('payment')
      interval = mock('interval')
      ends_at = now + 1.month

      Subscription.stubs(:includes).with(:customer, :plan, :payment_method).returns(relation)
      relation.stubs(:find).with(123).returns(subscription)

      subscription.stubs(:customer).returns(customer)
      subscription.stubs(:plan).returns(plan)
      subscription.stubs(:active?).returns(true)
      subscription.stubs(:renewal_due_at).returns(now)
      subscription.stubs(:currency).returns('GBP')
      subscription.stubs(:payment_method).returns(payment_method)
      plan.stubs(:price_cents).returns(2_500)
      plan.stubs(:name).returns('Plus')
      plan.stubs(:interval).returns(interval)

      Billing::Invoice.stubs(:create!).returns(invoice)
      Billing::LineItem.stubs(:create!)
      Payments::ChargeCustomer.stubs(:new).returns(charge)
      charge.stubs(:call).returns(payment)
      payment.stubs(:success?).returns(true)

      invoice.expects(:update!).with(status: 'paid', paid_at: now)

      interval.stubs(:months).returns(interval)
      interval.stubs(:from_now).with(now).returns(ends_at)
      subscription.stubs(:update!)
      Entitlements::Provisioner.stubs(:new).returns(mock(call: nil))
      CustomerMessenger.stubs(:new).returns(mock(send_renewal_receipt: nil))
      customer.stubs(:id).returns(456)
      subscription.stubs(:id).returns(123)
      invoice.stubs(:id).returns(789)
      Analytics.stubs(:track)

      Subscriptions::ProcessRenewal.call(subscription_id: 123, now: now)
    end

    test '#call updates the subscription period when payment succeeds' do
      now = Time.current
      subscription = mock('subscription')
      customer = mock('customer')
      plan = mock('plan')
      relation = mock('subscription relation')
      invoice = mock('invoice')
      payment_method = mock('payment method')
      charge = mock('charge')
      payment = mock('payment')
      interval = mock('interval')
      ends_at = now + 1.month

      Subscription.stubs(:includes).with(:customer, :plan, :payment_method).returns(relation)
      relation.stubs(:find).with(123).returns(subscription)

      subscription.stubs(:customer).returns(customer)
      subscription.stubs(:plan).returns(plan)
      subscription.stubs(:active?).returns(true)
      subscription.stubs(:renewal_due_at).returns(now)
      subscription.stubs(:currency).returns('GBP')
      subscription.stubs(:payment_method).returns(payment_method)
      plan.stubs(:price_cents).returns(2_500)
      plan.stubs(:name).returns('Plus')
      plan.stubs(:interval).returns(interval)

      Billing::Invoice.stubs(:create!).returns(invoice)
      Billing::LineItem.stubs(:create!)
      Payments::ChargeCustomer.stubs(:new).returns(charge)
      charge.stubs(:call).returns(payment)
      payment.stubs(:success?).returns(true)

      invoice.stubs(:update!)
      interval.stubs(:months).returns(interval)
      interval.stubs(:from_now).with(now).returns(ends_at)

      subscription.expects(:update!).with(
        status: 'active',
        current_period_started_at: now,
        current_period_ends_at: ends_at,
        renewal_due_at: ends_at,
        last_renewed_at: now
      )

      Entitlements::Provisioner.stubs(:new).returns(mock(call: nil))
      CustomerMessenger.stubs(:new).returns(mock(send_renewal_receipt: nil))
      customer.stubs(:id).returns(456)
      subscription.stubs(:id).returns(123)
      invoice.stubs(:id).returns(789)
      Analytics.stubs(:track)

      Subscriptions::ProcessRenewal.call(subscription_id: 123, now: now)
    end

    test '#call provisions entitlements when payment succeeds' do
      now = Time.current
      subscription = mock('subscription')
      customer = mock('customer')
      plan = mock('plan')
      relation = mock('subscription relation')
      invoice = mock('invoice')
      payment_method = mock('payment method')
      charge = mock('charge')
      payment = mock('payment')
      provisioner = mock('provisioner')
      interval = mock('interval')
      ends_at = now + 1.month

      Subscription.stubs(:includes).with(:customer, :plan, :payment_method).returns(relation)
      relation.stubs(:find).with(123).returns(subscription)

      subscription.stubs(:customer).returns(customer)
      subscription.stubs(:plan).returns(plan)
      subscription.stubs(:active?).returns(true)
      subscription.stubs(:renewal_due_at).returns(now)
      subscription.stubs(:currency).returns('GBP')
      subscription.stubs(:payment_method).returns(payment_method)
      plan.stubs(:price_cents).returns(2_500)
      plan.stubs(:name).returns('Plus')
      plan.stubs(:interval).returns(interval)

      Billing::Invoice.stubs(:create!).returns(invoice)
      Billing::LineItem.stubs(:create!)
      Payments::ChargeCustomer.stubs(:new).returns(charge)
      charge.stubs(:call).returns(payment)
      payment.stubs(:success?).returns(true)

      invoice.stubs(:update!)
      interval.stubs(:months).returns(interval)
      interval.stubs(:from_now).with(now).returns(ends_at)
      subscription.stubs(:update!)

      Entitlements::Provisioner.expects(:new).with(subscription: subscription).returns(provisioner)
      provisioner.expects(:call)

      CustomerMessenger.stubs(:new).returns(mock(send_renewal_receipt: nil))
      customer.stubs(:id).returns(456)
      subscription.stubs(:id).returns(123)
      invoice.stubs(:id).returns(789)
      Analytics.stubs(:track)

      Subscriptions::ProcessRenewal.call(subscription_id: 123, now: now)
    end

    test '#call sends a renewal receipt when payment succeeds' do
      now = Time.current
      subscription = mock('subscription')
      customer = mock('customer')
      plan = mock('plan')
      relation = mock('subscription relation')
      invoice = mock('invoice')
      payment_method = mock('payment method')
      charge = mock('charge')
      payment = mock('payment')
      messenger = mock('customer messenger')
      interval = mock('interval')
      ends_at = now + 1.month

      Subscription.stubs(:includes).with(:customer, :plan, :payment_method).returns(relation)
      relation.stubs(:find).with(123).returns(subscription)

      subscription.stubs(:customer).returns(customer)
      subscription.stubs(:plan).returns(plan)
      subscription.stubs(:active?).returns(true)
      subscription.stubs(:renewal_due_at).returns(now)
      subscription.stubs(:currency).returns('GBP')
      subscription.stubs(:payment_method).returns(payment_method)
      plan.stubs(:price_cents).returns(2_500)
      plan.stubs(:name).returns('Plus')
      plan.stubs(:interval).returns(interval)

      Billing::Invoice.stubs(:create!).returns(invoice)
      Billing::LineItem.stubs(:create!)
      Payments::ChargeCustomer.stubs(:new).returns(charge)
      charge.stubs(:call).returns(payment)
      payment.stubs(:success?).returns(true)

      invoice.stubs(:update!)
      interval.stubs(:months).returns(interval)
      interval.stubs(:from_now).with(now).returns(ends_at)
      subscription.stubs(:update!)
      Entitlements::Provisioner.stubs(:new).returns(mock(call: nil))

      CustomerMessenger.expects(:new).with(customer).returns(messenger)
      messenger.expects(:send_renewal_receipt).with(invoice: invoice)

      customer.stubs(:id).returns(456)
      subscription.stubs(:id).returns(123)
      invoice.stubs(:id).returns(789)
      Analytics.stubs(:track)

      Subscriptions::ProcessRenewal.call(subscription_id: 123, now: now)
    end

    test '#call tracks analytics when payment succeeds' do
      now = Time.current
      subscription = mock('subscription')
      customer = mock('customer')
      plan = mock('plan')
      relation = mock('subscription relation')
      invoice = mock('invoice')
      payment_method = mock('payment method')
      charge = mock('charge')
      payment = mock('payment')
      interval = mock('interval')
      ends_at = now + 1.month

      Subscription.stubs(:includes).with(:customer, :plan, :payment_method).returns(relation)
      relation.stubs(:find).with(123).returns(subscription)

      subscription.stubs(:customer).returns(customer)
      subscription.stubs(:plan).returns(plan)
      subscription.stubs(:active?).returns(true)
      subscription.stubs(:renewal_due_at).returns(now)
      subscription.stubs(:currency).returns('GBP')
      subscription.stubs(:payment_method).returns(payment_method)
      plan.stubs(:price_cents).returns(2_500)
      plan.stubs(:name).returns('Plus')
      plan.stubs(:interval).returns(interval)

      Billing::Invoice.stubs(:create!).returns(invoice)
      Billing::LineItem.stubs(:create!)
      Payments::ChargeCustomer.stubs(:new).returns(charge)
      charge.stubs(:call).returns(payment)
      payment.stubs(:success?).returns(true)

      invoice.stubs(:update!)
      interval.stubs(:months).returns(interval)
      interval.stubs(:from_now).with(now).returns(ends_at)
      subscription.stubs(:update!)
      Entitlements::Provisioner.stubs(:new).returns(mock(call: nil))
      CustomerMessenger.stubs(:new).returns(mock(send_renewal_receipt: nil))

      customer.stubs(:id).returns(456)
      subscription.stubs(:id).returns(123)
      invoice.stubs(:id).returns(789)

      Analytics.expects(:track).with(
        user_id: 456,
        event: 'Subscription Renewed',
        properties: { subscription_id: 123, invoice_id: 789 }
      )

      Subscriptions::ProcessRenewal.call(subscription_id: 123, now: now)
    end

    test '#call returns a failed result when payment fails' do
      now = Time.current
      subscription = mock('subscription')
      customer = mock('customer')
      plan = mock('plan')
      relation = mock('subscription relation')
      invoice = mock('invoice')
      payment_method = mock('payment method')
      charge = mock('charge')
      payment = mock('payment')

      Subscription.stubs(:includes).with(:customer, :plan, :payment_method).returns(relation)
      relation.stubs(:find).with(123).returns(subscription)

      subscription.stubs(:customer).returns(customer)
      subscription.stubs(:plan).returns(plan)
      subscription.stubs(:active?).returns(true)
      subscription.stubs(:renewal_due_at).returns(now)
      subscription.stubs(:currency).returns('GBP')
      subscription.stubs(:payment_method).returns(payment_method)
      plan.stubs(:price_cents).returns(2_500)
      plan.stubs(:name).returns('Plus')

      Billing::Invoice.stubs(:create!).returns(invoice)
      Billing::LineItem.stubs(:create!)
      Payments::ChargeCustomer.stubs(:new).returns(charge)
      charge.stubs(:call).returns(payment)
      payment.stubs(:success?).returns(false)
      payment.stubs(:failure_message).returns('Card declined')

      invoice.stubs(:update!)
      subscription.stubs(:update!)
      CustomerMessenger.stubs(:new).returns(mock(send_payment_failed: nil))

      result = Subscriptions::ProcessRenewal.call(subscription_id: 123, now: now)

      refute_predicate result, :success?
    end

    test '#call marks the invoice as failed when payment fails' do
      now = Time.current
      subscription = mock('subscription')
      customer = mock('customer')
      plan = mock('plan')
      relation = mock('subscription relation')
      invoice = mock('invoice')
      payment_method = mock('payment method')
      charge = mock('charge')
      payment = mock('payment')

      Subscription.stubs(:includes).with(:customer, :plan, :payment_method).returns(relation)
      relation.stubs(:find).with(123).returns(subscription)

      subscription.stubs(:customer).returns(customer)
      subscription.stubs(:plan).returns(plan)
      subscription.stubs(:active?).returns(true)
      subscription.stubs(:renewal_due_at).returns(now)
      subscription.stubs(:currency).returns('GBP')
      subscription.stubs(:payment_method).returns(payment_method)
      plan.stubs(:price_cents).returns(2_500)
      plan.stubs(:name).returns('Plus')

      Billing::Invoice.stubs(:create!).returns(invoice)
      Billing::LineItem.stubs(:create!)
      Payments::ChargeCustomer.stubs(:new).returns(charge)
      charge.stubs(:call).returns(payment)
      payment.stubs(:success?).returns(false)
      payment.stubs(:failure_message).returns('Card declined')

      invoice.expects(:update!).with(status: 'failed')
      subscription.stubs(:update!)
      CustomerMessenger.stubs(:new).returns(mock(send_payment_failed: nil))

      Subscriptions::ProcessRenewal.call(subscription_id: 123, now: now)
    end

    test '#call marks the subscription as past_due when payment fails' do
      now = Time.current
      subscription = mock('subscription')
      customer = mock('customer')
      plan = mock('plan')
      relation = mock('subscription relation')
      invoice = mock('invoice')
      payment_method = mock('payment method')
      charge = mock('charge')
      payment = mock('payment')

      Subscription.stubs(:includes).with(:customer, :plan, :payment_method).returns(relation)
      relation.stubs(:find).with(123).returns(subscription)

      subscription.stubs(:customer).returns(customer)
      subscription.stubs(:plan).returns(plan)
      subscription.stubs(:active?).returns(true)
      subscription.stubs(:renewal_due_at).returns(now)
      subscription.stubs(:currency).returns('GBP')
      subscription.stubs(:payment_method).returns(payment_method)
      plan.stubs(:price_cents).returns(2_500)
      plan.stubs(:name).returns('Plus')

      Billing::Invoice.stubs(:create!).returns(invoice)
      Billing::LineItem.stubs(:create!)
      Payments::ChargeCustomer.stubs(:new).returns(charge)
      charge.stubs(:call).returns(payment)
      payment.stubs(:success?).returns(false)
      payment.stubs(:failure_message).returns('Card declined')

      invoice.stubs(:update!)
      subscription.expects(:update!).with(status: 'past_due', last_payment_failed_at: now)
      CustomerMessenger.stubs(:new).returns(mock(send_payment_failed: nil))

      Subscriptions::ProcessRenewal.call(subscription_id: 123, now: now)
    end

    test '#call asks CustomerMessenger to send the payment failed message when payment fails' do
      now = Time.current
      subscription = mock('subscription')
      customer = mock('customer')
      plan = mock('plan')
      relation = mock('subscription relation')
      invoice = mock('invoice')
      payment_method = mock('payment method')
      charge = mock('charge')
      payment = mock('payment')
      messenger = mock('customer messenger')

      Subscription.stubs(:includes).with(:customer, :plan, :payment_method).returns(relation)
      relation.stubs(:find).with(123).returns(subscription)

      subscription.stubs(:customer).returns(customer)
      subscription.stubs(:plan).returns(plan)
      subscription.stubs(:active?).returns(true)
      subscription.stubs(:renewal_due_at).returns(now)
      subscription.stubs(:currency).returns('GBP')
      subscription.stubs(:payment_method).returns(payment_method)
      plan.stubs(:price_cents).returns(2_500)
      plan.stubs(:name).returns('Plus')

      Billing::Invoice.stubs(:create!).returns(invoice)
      Billing::LineItem.stubs(:create!)
      Payments::ChargeCustomer.stubs(:new).returns(charge)
      charge.stubs(:call).returns(payment)
      payment.stubs(:success?).returns(false)
      payment.stubs(:failure_message).returns('Card declined')

      invoice.stubs(:update!)
      subscription.stubs(:update!)

      CustomerMessenger.expects(:new).with(customer).returns(messenger)
      messenger.expects(:send_payment_failed).with(
        subscription: subscription,
        invoice: invoice,
        failure_message: 'Card declined'
      )

      Subscriptions::ProcessRenewal.call(subscription_id: 123, now: now)
    end

    test '#call adds the payment failure message to the result errors when payment fails' do
      now = Time.current
      subscription = mock('subscription')
      customer = mock('customer')
      plan = mock('plan')
      relation = mock('subscription relation')
      invoice = mock('invoice')
      payment_method = mock('payment method')
      charge = mock('charge')
      payment = mock('payment')

      Subscription.stubs(:includes).with(:customer, :plan, :payment_method).returns(relation)
      relation.stubs(:find).with(123).returns(subscription)

      subscription.stubs(:customer).returns(customer)
      subscription.stubs(:plan).returns(plan)
      subscription.stubs(:active?).returns(true)
      subscription.stubs(:renewal_due_at).returns(now)
      subscription.stubs(:currency).returns('GBP')
      subscription.stubs(:payment_method).returns(payment_method)
      plan.stubs(:price_cents).returns(2_500)
      plan.stubs(:name).returns('Plus')

      Billing::Invoice.stubs(:create!).returns(invoice)
      Billing::LineItem.stubs(:create!)
      Payments::ChargeCustomer.stubs(:new).returns(charge)
      charge.stubs(:call).returns(payment)
      payment.stubs(:success?).returns(false)
      payment.stubs(:failure_message).returns('Card declined')

      invoice.stubs(:update!)
      subscription.stubs(:update!)
      CustomerMessenger.stubs(:new).returns(mock(send_payment_failed: nil))

      result = Subscriptions::ProcessRenewal.call(subscription_id: 123, now: now)

      assert_equal ['Card declined'], result.errors
    end

    test '#call falls back to a generic message when payment failure_message is blank' do
      now = Time.current
      subscription = mock('subscription')
      customer = mock('customer')
      plan = mock('plan')
      relation = mock('subscription relation')
      invoice = mock('invoice')
      payment_method = mock('payment method')
      charge = mock('charge')
      payment = mock('payment')

      Subscription.stubs(:includes).with(:customer, :plan, :payment_method).returns(relation)
      relation.stubs(:find).with(123).returns(subscription)

      subscription.stubs(:customer).returns(customer)
      subscription.stubs(:plan).returns(plan)
      subscription.stubs(:active?).returns(true)
      subscription.stubs(:renewal_due_at).returns(now)
      subscription.stubs(:currency).returns('GBP')
      subscription.stubs(:payment_method).returns(payment_method)
      plan.stubs(:price_cents).returns(2_500)
      plan.stubs(:name).returns('Plus')

      Billing::Invoice.stubs(:create!).returns(invoice)
      Billing::LineItem.stubs(:create!)
      Payments::ChargeCustomer.stubs(:new).returns(charge)
      charge.stubs(:call).returns(payment)
      payment.stubs(:success?).returns(false)
      payment.stubs(:failure_message).returns(nil)

      invoice.stubs(:update!)
      subscription.stubs(:update!)
      CustomerMessenger.stubs(:new).returns(mock(send_payment_failed: nil))

      result = Subscriptions::ProcessRenewal.call(subscription_id: 123, now: now)

      assert_equal ['Payment failed'], result.errors
    end

    test '#call returns a not found error when the subscription cannot be loaded' do
      relation = mock('subscription relation')

      Subscription.stubs(:includes).with(:customer, :plan, :payment_method).returns(relation)
      relation.stubs(:find).with(123).raises(ActiveRecord::RecordNotFound)

      result = Subscriptions::ProcessRenewal.call(subscription_id: 123, now: Time.current)

      assert_equal ['Subscription not found'], result.errors
    end
  end
end
