import React, { useState } from 'react';
import {
  X,
  Lock,
  Mail,
  UserPlus,
  LogIn,
  LogOut,
  ShieldCheck,
  Cloud,
  CheckCircle2,
  AlertCircle,
  Loader2,
  RefreshCw,
  Smartphone
} from 'lucide-react';
import {
  SupabaseAuthSession,
  signInWithEmail,
  signUpWithEmail
} from '../utils/supabaseAuth';

interface AuthModalProps {
  isOpen: boolean;
  onClose: () => void;
  authSession: SupabaseAuthSession | null;
  supabaseUrl: string;
  supabaseAnonKey: string;
  isSyncing: boolean;
  lastSyncedAt: string | null;
  onAuthSuccess: (session: SupabaseAuthSession) => Promise<void>;
  onSignOut: () => Promise<void>;
  onSyncNow: () => Promise<void>;
}

export const AuthModal: React.FC<AuthModalProps> = ({
  isOpen,
  onClose,
  authSession,
  supabaseUrl,
  supabaseAnonKey,
  isSyncing,
  lastSyncedAt,
  onAuthSuccess,
  onSignOut,
  onSyncNow
}) => {
  const [mode, setMode] = useState<'signin' | 'signup'>('signin');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [confirmPassword, setConfirmPassword] = useState('');
  const [isSubmitting, setIsSubmitting] = useState(false);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);
  const [infoMsg, setInfoMsg] = useState<string | null>(null);

  if (!isOpen) return null;

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setErrorMsg(null);
    setInfoMsg(null);

    const trimmedEmail = email.trim();
    if (!trimmedEmail || !trimmedEmail.includes('@')) {
      setErrorMsg('Please enter a valid email address.');
      return;
    }
    if (password.length < 6) {
      setErrorMsg('Password must be at least 6 characters.');
      return;
    }
    if (mode === 'signup' && password !== confirmPassword) {
      setErrorMsg('Passwords do not match.');
      return;
    }

    setIsSubmitting(true);
    try {
      if (mode === 'signin') {
        const session = await signInWithEmail(trimmedEmail, password, supabaseUrl, supabaseAnonKey);
        await onAuthSuccess(session);
        setPassword('');
        setConfirmPassword('');
        onClose();
      } else {
        const result = await signUpWithEmail(trimmedEmail, password, supabaseUrl, supabaseAnonKey);
        if (result.session) {
          await onAuthSuccess(result.session);
          setPassword('');
          setConfirmPassword('');
          onClose();
        } else if (result.needsEmailConfirmation) {
          setInfoMsg(
            `Account created for ${result.email}! Check your inbox to confirm your email, then sign in.`
          );
          setMode('signin');
          setPassword('');
          setConfirmPassword('');
        }
      }
    } catch (err: any) {
      setErrorMsg(err?.message || 'Authentication failed. Please check your email and password.');
    } finally {
      setIsSubmitting(false);
    }
  };

  const handleSignOutClick = async () => {
    setIsSubmitting(true);
    try {
      await onSignOut();
      onClose();
    } finally {
      setIsSubmitting(false);
    }
  };

  return (
    <div className="fixed inset-0 z-50 bg-black/75 backdrop-blur-sm flex items-center justify-center p-4">
      <div className="w-full max-w-md bg-[#13161F] border border-[#252A37] rounded-2xl shadow-2xl overflow-hidden animate-in fade-in zoom-in-95 duration-150">
        {/* Header */}
        <div className="px-6 py-4 border-b border-[#222631] bg-[#161922] flex items-center justify-between">
          <div className="flex items-center space-x-2.5">
            <div className="w-8 h-8 rounded-xl bg-emerald-500/15 border border-emerald-500/40 flex items-center justify-center text-emerald-400">
              <ShieldCheck className="w-4 h-4" />
            </div>
            <div>
              <h2 className="text-sm font-extrabold text-white">
                {authSession ? 'Private Cloud Account' : 'Table Mate Account'}
              </h2>
              <p className="text-[11px] text-gray-400">
                {authSession
                  ? 'Your sessions & hands are private to your login'
                  : 'Sign in to sync across your phone & laptop'}
              </p>
            </div>
          </div>
          <button
            type="button"
            onClick={onClose}
            className="p-1.5 rounded-lg text-gray-400 hover:text-white hover:bg-[#222736] transition"
          >
            <X className="w-4 h-4" />
          </button>
        </div>

        <div className="p-6 space-y-5">
          {authSession ? (
            <>
              {/* Signed-In Status Card */}
              <div className="bg-emerald-950/20 border border-emerald-500/35 rounded-xl p-4 space-y-3">
                <div className="flex items-center space-x-3">
                  <div className="w-10 h-10 rounded-full bg-emerald-600/30 border border-emerald-500/50 flex items-center justify-center text-sm font-extrabold text-emerald-300 uppercase">
                    {(authSession.user.email || 'U')[0]}
                  </div>
                  <div className="min-w-0 flex-1">
                    <div className="text-xs font-bold text-white truncate">
                      {authSession.user.email}
                    </div>
                    <div className="flex items-center space-x-1.5 text-[11px] text-emerald-400 mt-0.5">
                      <CheckCircle2 className="w-3.5 h-3.5 shrink-0" />
                      <span>Private Cloud Sync Active</span>
                    </div>
                  </div>
                </div>

                {lastSyncedAt && (
                  <div className="text-[11px] text-gray-400 border-t border-emerald-500/20 pt-2">
                    Last synced: {new Date(lastSyncedAt).toLocaleString()}
                  </div>
                )}
              </div>

              <div className="bg-[#181C27] border border-[#262C3D] rounded-xl p-3.5 text-[11px] text-gray-300 space-y-1.5">
                <div className="font-bold text-white flex items-center space-x-1.5">
                  <Smartphone className="w-3.5 h-3.5 text-primary" />
                  <span>Phone + Laptop Sync</span>
                </div>
                <p className="text-gray-400 leading-relaxed">
                  Add this site to your iPhone or Android Home Screen, sign in with the same email, and every live session & hand you log at the table will automatically appear in your private database.
                </p>
              </div>

              <div className="flex items-center justify-between gap-2.5 pt-1">
                <button
                  type="button"
                  disabled={isSyncing}
                  onClick={() => onSyncNow()}
                  className="flex-1 flex items-center justify-center space-x-2 px-4 py-2.5 rounded-xl bg-emerald-600/20 hover:bg-emerald-600/30 border border-emerald-500/40 text-xs font-bold text-emerald-300 transition disabled:opacity-50"
                >
                  <RefreshCw className={`w-3.5 h-3.5 ${isSyncing ? 'animate-spin' : ''}`} />
                  <span>{isSyncing ? 'Syncing...' : 'Sync Cloud Now'}</span>
                </button>

                <button
                  type="button"
                  disabled={isSubmitting}
                  onClick={handleSignOutClick}
                  className="flex items-center justify-center space-x-1.5 px-4 py-2.5 rounded-xl bg-rose-500/15 hover:bg-rose-500/25 border border-rose-500/35 text-xs font-bold text-rose-300 transition"
                >
                  <LogOut className="w-3.5 h-3.5" />
                  <span>Sign Out</span>
                </button>
              </div>
            </>
          ) : (
            <>
              {/* Mode Switch */}
              <div className="grid grid-cols-2 gap-1.5 p-1 bg-[#0E1016] border border-[#222631] rounded-xl">
                <button
                  type="button"
                  onClick={() => {
                    setMode('signin');
                    setErrorMsg(null);
                  }}
                  className={`flex items-center justify-center space-x-1.5 py-2 rounded-lg text-xs font-bold transition ${
                    mode === 'signin'
                      ? 'bg-[#202636] text-white shadow'
                      : 'text-gray-400 hover:text-white'
                  }`}
                >
                  <LogIn className="w-3.5 h-3.5" />
                  <span>Sign In</span>
                </button>
                <button
                  type="button"
                  onClick={() => {
                    setMode('signup');
                    setErrorMsg(null);
                  }}
                  className={`flex items-center justify-center space-x-1.5 py-2 rounded-lg text-xs font-bold transition ${
                    mode === 'signup'
                      ? 'bg-[#202636] text-white shadow'
                      : 'text-gray-400 hover:text-white'
                  }`}
                >
                  <UserPlus className="w-3.5 h-3.5" />
                  <span>Create Account</span>
                </button>
              </div>

              <form onSubmit={handleSubmit} className="space-y-3.5">
                <div className="space-y-1">
                  <label className="text-[11px] font-bold uppercase tracking-wider text-gray-400 block">
                    Email
                  </label>
                  <div className="relative">
                    <Mail className="w-4 h-4 text-gray-500 absolute left-3 top-1/2 -translate-y-1/2" />
                    <input
                      type="email"
                      autoComplete="email"
                      required
                      value={email}
                      onChange={e => setEmail(e.target.value)}
                      placeholder="you@example.com"
                      className="w-full bg-[#0E1016] border border-[#282F40] rounded-xl pl-9 pr-3 py-2.5 text-xs text-white placeholder-gray-600 focus:outline-none focus:border-emerald-500"
                    />
                  </div>
                </div>

                <div className="space-y-1">
                  <label className="text-[11px] font-bold uppercase tracking-wider text-gray-400 block">
                    Password
                  </label>
                  <div className="relative">
                    <Lock className="w-4 h-4 text-gray-500 absolute left-3 top-1/2 -translate-y-1/2" />
                    <input
                      type="password"
                      autoComplete={mode === 'signin' ? 'current-password' : 'new-password'}
                      required
                      minLength={6}
                      value={password}
                      onChange={e => setPassword(e.target.value)}
                      placeholder="At least 6 characters"
                      className="w-full bg-[#0E1016] border border-[#282F40] rounded-xl pl-9 pr-3 py-2.5 text-xs text-white placeholder-gray-600 focus:outline-none focus:border-emerald-500"
                    />
                  </div>
                </div>

                {mode === 'signup' && (
                  <div className="space-y-1">
                    <label className="text-[11px] font-bold uppercase tracking-wider text-gray-400 block">
                      Confirm Password
                    </label>
                    <div className="relative">
                      <Lock className="w-4 h-4 text-gray-500 absolute left-3 top-1/2 -translate-y-1/2" />
                      <input
                        type="password"
                        autoComplete="new-password"
                        required
                        minLength={6}
                        value={confirmPassword}
                        onChange={e => setConfirmPassword(e.target.value)}
                        placeholder="Re-enter password"
                        className="w-full bg-[#0E1016] border border-[#282F40] rounded-xl pl-9 pr-3 py-2.5 text-xs text-white placeholder-gray-600 focus:outline-none focus:border-emerald-500"
                      />
                    </div>
                  </div>
                )}

                {errorMsg && (
                  <div className="flex items-start space-x-2 px-3 py-2.5 rounded-xl bg-rose-500/10 border border-rose-500/35 text-xs text-rose-300">
                    <AlertCircle className="w-4 h-4 shrink-0 mt-0.5 text-rose-400" />
                    <span>{errorMsg}</span>
                  </div>
                )}

                {infoMsg && (
                  <div className="flex items-start space-x-2 px-3 py-2.5 rounded-xl bg-emerald-500/10 border border-emerald-500/35 text-xs text-emerald-300">
                    <CheckCircle2 className="w-4 h-4 shrink-0 mt-0.5 text-emerald-400" />
                    <span>{infoMsg}</span>
                  </div>
                )}

                <button
                  type="submit"
                  disabled={isSubmitting}
                  className="w-full flex items-center justify-center space-x-2 py-2.5 rounded-xl bg-emerald-600 hover:bg-emerald-500 text-xs font-extrabold text-white shadow-lg transition disabled:opacity-50"
                >
                  {isSubmitting ? (
                    <Loader2 className="w-4 h-4 animate-spin" />
                  ) : mode === 'signin' ? (
                    <LogIn className="w-4 h-4" />
                  ) : (
                    <UserPlus className="w-4 h-4" />
                  )}
                  <span>
                    {isSubmitting
                      ? 'Please wait...'
                      : mode === 'signin'
                      ? 'Sign In & Sync My Data'
                      : 'Create Free Private Account'}
                  </span>
                </button>
              </form>

              <div className="pt-3 border-t border-[#222631] flex flex-col space-y-2.5">
                <div className="flex items-start space-x-2 text-[11px] text-gray-400">
                  <Cloud className="w-4 h-4 text-emerald-400 shrink-0 mt-0.5" />
                  <span>
                    Each account has its own private workspace. Nobody else can view or edit your sessions or hands.
                  </span>
                </div>
                <button
                  type="button"
                  onClick={onClose}
                  className="w-full py-2 rounded-xl bg-[#1A1E2B] hover:bg-[#23293A] border border-[#2A3144] text-xs font-semibold text-gray-300 hover:text-white transition"
                >
                  Continue in Local-Only Mode (This Device Only)
                </button>
              </div>
            </>
          )}
        </div>
      </div>
    </div>
  );
};
