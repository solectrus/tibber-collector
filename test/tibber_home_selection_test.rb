require 'test_helper'
require 'webmock/minitest'

require 'tibber'
require 'config'

class TibberHomeSelectionTest < Minitest::Test
  EMPTY_HOME = {
    currentSubscription: { priceInfo: { today: [], tomorrow: [] } },
  }.freeze

  PRICED_HOME = {
    currentSubscription: {
      priceInfo: {
        today: [
          { total: 0.25, startsAt: '2026-12-22T00:00:00+01:00', level: 'NORMAL' }
        ],
        tomorrow: [],
      },
    },
  }.freeze

  def test_empty_prices
    price_info, out = fetch([EMPTY_HOME])

    assert_nil price_info
    assert_match(/no active Tibber subscription/, out)
    refute_match(/OK/, out)
  end

  def test_skips_home_with_empty_prices
    price_info, out = fetch([EMPTY_HOME, PRICED_HOME])

    assert_in_delta 0.25, price_info.today.first.total
    assert_equal "OK (using home 2 of 2, homes with prices: 1)\n", out
  end

  def test_logs_number_of_homes_with_prices
    _, out = fetch([PRICED_HOME, EMPTY_HOME, PRICED_HOME])

    assert_equal "OK (using home 1 of 3, homes with prices: 2)\n", out
  end

  def test_single_home_is_logged_without_details
    _, out = fetch([PRICED_HOME])

    assert_equal "OK\n", out
  end

  def test_nested_error_is_reported_without_switching_home
    price_info, out =
      fetch(
        [{ currentSubscription: { priceInfo: nil } }, PRICED_HOME],
        error_path: ['viewer', 'homes', 0, 'currentSubscription', 'priceInfo'],
      )

    assert_nil price_info
    assert_match(/Error: upstream failure/, out)
    refute_match(/no active Tibber subscription/, out)
  end

  def test_failed_home_is_not_replaced_by_other_home
    price_info, out =
      fetch([nil, PRICED_HOME], error_path: ['viewer', 'homes', 0])

    assert_nil price_info
    assert_match(/Error: upstream failure/, out)
  end

  def test_ignores_error_of_unused_home
    price_info, out =
      fetch(
        [PRICED_HOME, { currentSubscription: nil }],
        error_path: ['viewer', 'homes', 1, 'currentSubscription'],
      )

    assert_in_delta 0.25, price_info.today.first.total
    assert_match(/OK/, out)
  end

  private

  def fetch(homes, error_path: nil)
    body = { data: { viewer: { homes: } } }
    body[:errors] = [{ message: 'upstream failure', path: error_path }] if error_path

    stub_request(:post, Tibber::BASE_URL).to_return(status: 200, body: body.to_json)

    price_info = nil
    out, err =
      capture_io { price_info = Tibber.new(config: Config.from_env).price_info }

    assert_empty(err)
    [price_info, out]
  end
end
