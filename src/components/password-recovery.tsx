import { useEffect, useState } from "react";
import { Loader2 } from "lucide-react";
import { toast } from "sonner";
import { supabase } from "@/integrations/supabase/client";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog";

/**
 * Opens when someone arrives from a password-reset email (from this site or the iOS app).
 * Supabase signs them in from the link and fires PASSWORD_RECOVERY; we then ask for a new
 * password and save it with updateUser.
 */
// Captured when this module loads, before Supabase reads the link and clears the hash.
const arrivedFromRecoveryLink =
  typeof window !== "undefined" && window.location.hash.includes("type=recovery");

export function PasswordRecoveryDialog() {
  const [open, setOpen] = useState(false);
  const [password, setPassword] = useState("");
  const [confirm, setConfirm] = useState("");
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    // The event can fire before this mounts, so also check how the page was opened.
    if (arrivedFromRecoveryLink) setOpen(true);
    const { data: sub } = supabase.auth.onAuthStateChange((event) => {
      if (event === "PASSWORD_RECOVERY") setOpen(true);
    });
    return () => sub.subscription.unsubscribe();
  }, []);

  const tooShort = password.length > 0 && password.length < 6;
  const mismatch = confirm.length > 0 && confirm !== password;
  const canSave = password.length >= 6 && password === confirm && !saving;

  async function save(e: React.FormEvent) {
    e.preventDefault();
    if (!canSave) return;
    setSaving(true);
    const { error } = await supabase.auth.updateUser({ password });
    setSaving(false);
    if (error) {
      toast.error(error.message || "Couldn't update your password");
      return;
    }
    toast.success("Password updated. Use it to sign in on your other devices.");
    setOpen(false);
    setPassword("");
    setConfirm("");
    if (window.location.hash) {
      history.replaceState(null, "", window.location.pathname + window.location.search);
    }
  }

  return (
    <Dialog open={open} onOpenChange={setOpen}>
      <DialogContent className="max-w-sm">
        <DialogHeader>
          <DialogTitle>Set a new password</DialogTitle>
          <DialogDescription>
            You're signed in from your reset link. Choose a new password for OdoLog.
          </DialogDescription>
        </DialogHeader>
        <form onSubmit={save} className="space-y-3">
          <input
            type="password"
            autoComplete="new-password"
            placeholder="New password"
            value={password}
            onChange={(e) => setPassword(e.target.value)}
            className="w-full rounded-xl glass-input glass-input-focus px-4 py-3 text-sm"
            autoFocus
          />
          <input
            type="password"
            autoComplete="new-password"
            placeholder="Confirm new password"
            value={confirm}
            onChange={(e) => setConfirm(e.target.value)}
            className="w-full rounded-xl glass-input glass-input-focus px-4 py-3 text-sm"
          />
          {(tooShort || mismatch) && (
            <p className="text-xs text-destructive">
              {tooShort ? "Use at least 6 characters." : "Passwords don't match."}
            </p>
          )}
          <DialogFooter>
            <button
              type="submit"
              disabled={!canSave}
              className="press flex w-full items-center justify-center gap-2 rounded-xl bg-primary py-3 text-sm font-medium text-primary-foreground transition hover:opacity-90 disabled:opacity-60"
            >
              {saving && <Loader2 className="h-4 w-4 animate-spin" />}
              Save password
            </button>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
  );
}
