require 'test_helper'
require 'webmock/minitest'

require 'tibber'
require 'config'

class TibberTest < Minitest::Test
  def test_price_info_success
    config = Config.from_env

    VCR.use_cassette('tibber_success') do
      out, err =
        capture_io do
          price_info = Tibber.new(config:).price_info

          assert_kind_of Array, price_info.today

          price_info.today.each do |p|
            assert_kind_of String, p.starts_at
            assert_kind_of Float, p.total
            assert_includes(
              %w[CHEAP VERY_CHEAP NORMAL EXPENSIVE VERY_EXPENSIVE],
              p.level,
            )
          end
        end

      assert_match(/OK/, out)
      assert_empty(err)
    end
  end

  def test_price_info_invalid_token
    config = Config.from_env(tibber_token: 'invalid_token')

    VCR.use_cassette('tibber_invalid_token') do
      out, err = capture_io { Tibber.new(config:).price_info }

      assert_match(/invalid token/, out)
      assert_empty(err)
    end
  end

  def test_price_info_error500
    config = Config.from_env

    stub_request(:post, Tibber::BASE_URL).to_return(status: 500)

    out, err = capture_io { Tibber.new(config:).price_info }

    assert_match(/Error 500/, out)
    assert_empty(err)
  end

  def test_price_info_without_subscription
    stub_homes([{ currentSubscription: nil }])

    price_info = :unset
    out, err =
      capture_io { price_info = Tibber.new(config: Config.from_env).price_info }

    assert_nil price_info
    assert_match(/no active Tibber subscription/, out)
    refute_match(/OK/, out)
    assert_empty(err)
  end

  def test_price_info_without_homes
    stub_homes([])

    price_info = :unset
    out, err =
      capture_io { price_info = Tibber.new(config: Config.from_env).price_info }

    assert_nil price_info
    assert_match(/no active Tibber subscription/, out)
    assert_empty(err)
  end

  def test_price_info_skips_home_without_subscription
    price = { total: 0.25, startsAt: '2026-12-22T00:00:00+01:00', level: 'NORMAL' }
    stub_homes(
      [
        { currentSubscription: nil },
        { currentSubscription: { priceInfo: { today: [price], tomorrow: [] } } }
      ],
    )

    out, err =
      capture_io do
        price_info = Tibber.new(config: Config.from_env).price_info

        assert_in_delta 0.25, price_info.today.first.total
      end

    assert_match(/OK/, out)
    assert_empty(err)
  end

  def test_dump_schema
    VCR.use_cassette('tibber_schema') do
      config = Config.from_env
      Tibber.new(config:).dump_schema
    end
  end

  private

  def stub_homes(homes)
    stub_request(:post, Tibber::BASE_URL).to_return(
      status: 200,
      headers: { 'Content-Type' => 'application/json' },
      body: { data: { viewer: { homes: } } }.to_json,
    )
  end
end
