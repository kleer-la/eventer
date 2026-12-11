# frozen_string_literal: true

require 'aws-sdk-cloudfront'

# Tells the CDN in front of the image bucket to drop its copy of images that
# were replaced or deleted under the same name. Without it the CDN keeps
# serving the old file for up to 24 h, and a ?v= in the URL does not help: the
# distribution leaves the query string out of its cache key.
#
# The distribution comes from KEVENTER_CDN_DISTRIBUTION_ID; the app's AWS key
# needs cloudfront:CreateInvalidation on it. Unset (development, tests), it
# only says the old copy may linger.
class CdnInvalidation
  DISTRIBUTION_ENV = 'KEVENTER_CDN_DISTRIBUTION_ID'
  LINGERS = 'The CDN may keep serving the previous version for up to 24 h'

  class << self
    attr_writer :client

    def configured? = ENV[DISTRIBUTION_ENV].present?

    # Returns a sentence for the person who changed the images: whether the
    # CDN was told, or why the old copy may still show. `deleted` says the
    # files are gone, so there is no new version to show.
    def call(keys, deleted: false)
      return "#{LINGERS} (no CDN is configured here)." unless configured?

      invalidate(keys.compact.flat_map { |key| paths_for(key) }.uniq)
      outcome = deleted ? 'it stops being served' : 'the new version shows everywhere'
      "The CDN was told to drop its old copy: #{outcome} within a few minutes."
    rescue Aws::Errors::ServiceError => e
      Rails.logger.warn "CDN invalidation failed for #{keys.inspect}: #{e.message}"
      "#{LINGERS}: the CDN refused to drop it (#{e.class.name.demodulize})."
    end

    private

    def invalidate(paths)
      client.create_invalidation(distribution_id: ENV.fetch(DISTRIBUTION_ENV), invalidation_batch: {
                                   paths: { quantity: paths.size, items: paths },
                                   caller_reference: SecureRandom.uuid
                                 })
    end

    # Content writes a space as '+' or as '%20', and the CDN caches each URL on
    # its own.
    def paths_for(key)
      [FileStoreService.encoded_key(key), FileStoreService.encoded_key(key, ERB::Util.method(:url_encode))]
        .uniq.map { |path| "/#{path}" }
    end

    def client
      @client ||= Aws::CloudFront::Client.new(region: 'us-east-1',
                                              access_key_id: ENV.fetch('KEVENTER_AWS_ACCESS_KEY_ID', nil),
                                              secret_access_key: ENV.fetch('KEVENTER_AWS_SECRET_ACCESS_KEY', nil))
    end
  end
end
