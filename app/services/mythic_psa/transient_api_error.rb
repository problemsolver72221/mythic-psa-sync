module MythicPsa
  # A transient failure (429 rate limit, 5xx, timeout, connection failure)
  # that exhausted all retry attempts.
  class TransientApiError < ApiError; end
end
