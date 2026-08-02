module MythicPsa
  # The API key is missing/invalid, or the account otherwise can't be
  # authenticated. This should always abort a sync before it writes anything.
  class AuthenticationError < Error; end
end
