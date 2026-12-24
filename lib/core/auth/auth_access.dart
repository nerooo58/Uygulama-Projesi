enum AuthAccess { signIn, verifyEmail, application }

AuthAccess authAccessFor({
  required bool isSignedIn,
  required bool emailVerified,
}) {
  if (!isSignedIn) return AuthAccess.signIn;
  if (!emailVerified) return AuthAccess.verifyEmail;
  return AuthAccess.application;
}
