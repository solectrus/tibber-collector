require 'dotenv/load'
require 'active_support/core_ext/kernel/reporting'
require_relative 'app_version'

# Suppress warning about circular dependency in gem "graphql-client"
# https://github.com/github/graphql-client/pull/304
silence_warnings do
  require 'graphql/client'
  require 'graphql/client/http'
end

class Tibber
  def initialize(config:)
    @config = config
  end

  attr_reader :config

  def price_info
    response = Client.query(PRICE_INFO_QUERY, context: { config: })

    if response.errors.any?
      puts "Error #{response.errors[:data].join(', ')}"
      return
    end

    homes = response.data.viewer.homes
    index = find_home_index(homes)

    unless index
      puts "Error: #{missing_prices_reason(response)}"
      return
    end

    puts "OK#{home_details(homes, index)}"
    homes[index].current_subscription.price_info
  end

  def dump_schema
    FileUtils.rm_f(SCHEMA_FILENAME)

    GraphQL::Client.dump_schema(HTTP, SCHEMA_FILENAME, context: { config: })
  end

  BASE_URL = 'https://api.tibber.com/v1-beta/gql'.freeze
  SCHEMA_FILENAME = 'schema.json'.freeze

  def self.user_agent
    ['SOLECTRUS/Tibber-Collector', AppVersion.current].compact.join('/')
  end

  HTTP =
    GraphQL::Client::HTTP.new(BASE_URL) do
      def headers(context)
        return {} unless context[:config]

        {
          'Authorization' => "Bearer #{context[:config].tibber_token}",
          'User-Agent' => Tibber.user_agent,
        }
      end
    end

  Schema =
    GraphQL::Client.load_schema(
      File.exist?(SCHEMA_FILENAME) ? SCHEMA_FILENAME : HTTP,
    )

  Client = GraphQL::Client.new(schema: Schema, execute: HTTP)

  PRICE_INFO_QUERY = Client.parse <<-GRAPHQL
    query {
      viewer {
        homes {
          currentSubscription{
            priceInfo(resolution: QUARTER_HOURLY) {
              today {
                total
                startsAt
                level
              }
              tomorrow {
                total
                startsAt
                level
              }
            }
          }
        }
      }
    }
  GRAPHQL

  private

  # A home without an active subscription (e.g. contract ended or not yet
  # started) has no current_subscription or empty price lists, so use the
  # first home that has prices.
  def find_home_index(homes)
    homes.each_with_index do |home, index|
      return index if prices?(home)

      # Prices are missing because of an API error, so do not fall back to the
      # prices of a different home.
      return nil if homes.errors.all[index].any?
    end

    nil
  end

  def prices?(home)
    price_info = home&.current_subscription&.price_info

    price_info && (price_info.today + price_info.tomorrow).any?
  end

  # Make the choice visible in the log if there is more than one home
  def home_details(homes, index)
    return if homes.size < 2

    " (using home #{index + 1} of #{homes.size}, " \
      "homes with prices: #{homes.count { prices?(it) }})"
  end

  # Errors of nested fields are only included in `errors.all`
  def missing_prices_reason(response)
    messages = response.errors.all[:data]
    return messages.join(', ') if messages.any?

    'No prices available (no active Tibber subscription?)'
  end
end
