import {
  type Auth,
  type Unsubscribe,
  type User,
  createUserWithEmailAndPassword,
  onIdTokenChanged,
  reload,
  sendEmailVerification,
  sendPasswordResetEmail,
  signInWithEmailAndPassword,
  signOut,
} from 'firebase/auth';

export class AuthService {
  private readonly auth: Auth;

  constructor(auth: Auth) {
    this.auth = auth;
  }

  get currentUser(): User | null {
    return this.auth.currentUser;
  }

  subscribeUserChanges(
    onNext: (user: User | null) => void,
    onError: (error: Error) => void,
  ): Unsubscribe {
    return onIdTokenChanged(this.auth, onNext, onError);
  }

  async createAccount(email: string, password: string): Promise<void> {
    const credential = await createUserWithEmailAndPassword(
      this.auth,
      email.trim(),
      password,
    );
    if (!credential.user.emailVerified) {
      await sendEmailVerification(credential.user);
    }
  }

  async signIn(email: string, password: string): Promise<void> {
    await signInWithEmailAndPassword(this.auth, email.trim(), password);
  }

  async sendVerificationEmail(): Promise<void> {
    const user = this.auth.currentUser;
    if (!user) {
      throw new Error('Doğrulama e-postası için oturum açılması gerekir.');
    }
    if (!user.emailVerified) {
      await sendEmailVerification(user);
    }
  }

  async refreshCurrentUser(): Promise<void> {
    const user = this.auth.currentUser;
    if (!user) return;
    await reload(user);
    await this.auth.currentUser?.getIdToken(true);
  }

  async sendPasswordResetEmail(email: string): Promise<void> {
    await sendPasswordResetEmail(this.auth, email.trim());
  }

  async signOut(): Promise<void> {
    await signOut(this.auth);
  }
}
