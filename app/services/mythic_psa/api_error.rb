module MythicPsa
  # A non-retryable error response from the API (4xx other than auth, or a
  # 2xx envelope whose body reports `"status":"error"`).
  class ApiError < Error
    attr_reader :status, :body

    def initialize(message, status: nil, body: nil)
      super(message)
      @status = status
      @body = body
    end
  end
end
