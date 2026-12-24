export enum AuthAccess {
  signIn = 'signIn',
  verifyEmail = 'verifyEmail',
  application = 'application',
}

export function authAccessFor({
  isSignedIn,
  emailVerified,
}: {
  isSignedIn: boolean;
  emailVerified: boolean;
}): AuthAccess {
  if (!isSignedIn) return AuthAccess.signIn;
  if (!emailVerified) return AuthAccess.verifyEmail;
  return AuthAccess.application;
}
