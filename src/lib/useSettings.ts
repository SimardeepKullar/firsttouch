import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { useAuth } from './auth';
import { fetchMyCurrentSeasons } from './mySeasons';
import { allSeasonsPaid } from './seasonSummary';
import { supabase } from './supabase';
import type { ThemeMode } from './themeMode';

export type MySettings = { theme: ThemeMode | null };

/** Your saved settings. `theme` is null until you have ever picked one (there is no row yet). */
export function useMySettings() {
  const { session } = useAuth();
  const userId = session?.user.id;

  return useQuery({
    queryKey: ['settings', userId],
    enabled: !!userId,
    queryFn: async (): Promise<MySettings> => {
      if (!userId) throw new Error('Not signed in.');
      const { data, error } = await supabase
        .from('player_settings')
        .select('theme')
        .eq('player_id', userId)
        .maybeSingle();
      if (error) throw error;
      return { theme: data?.theme ?? null };
    },
  });
}

/** Saves the Appearance choice to your row (creating it the first time). */
export function useSaveTheme() {
  const { session } = useAuth();
  const queryClient = useQueryClient();
  const userId = session?.user.id;

  return useMutation({
    mutationFn: async (theme: ThemeMode) => {
      if (!userId) throw new Error('Not signed in.');
      const { error } = await supabase
        .from('player_settings')
        .upsert({ player_id: userId, theme }, { onConflict: 'player_id' });
      if (error) throw error;
    },
    onSuccess: (_data, theme) => {
      queryClient.setQueryData<MySettings>(['settings', userId], { theme });
    },
  });
}

/** Your pass for the current season: `{ paid }`, or `null` when there is no current season.
 *  No season_passes row counts as not paid, like on Home. */
export function useMyPass() {
  const { session } = useAuth();
  const userId = session?.user.id;

  return useQuery({
    queryKey: ['my-pass', userId],
    enabled: !!userId,
    queryFn: async (): Promise<{ paid: boolean } | null> => {
      if (!userId) throw new Error('Not signed in.');
      // One current season per group, and I may be in two groups: paid means paid for all of them.
      const seasons = await fetchMyCurrentSeasons();
      if (seasons.length === 0) return null;

      const passes = await supabase
        .from('season_passes')
        .select('season_id, paid')
        .in('season_id', seasons.map((s) => s.id))
        .eq('player_id', userId);
      if (passes.error) throw passes.error;
      return { paid: allSeasonsPaid(seasons.map((s) => s.id), passes.data) };
    },
  });
}

/** Changes your display name through the update_my_name database function. */
export function useUpdateName() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: async (name: string) => {
      const { error } = await supabase.rpc('update_my_name', { new_name: name });
      if (error) throw error;
    },
    // The name shows on Home, in rosters and in lists. Rather than hunt for each cached copy,
    // mark everything as out of date: whatever is on screen refetches, the rest on next use.
    onSuccess: () => queryClient.invalidateQueries(),
  });
}

/** Deletes your account for good, then clears this browser's session. */
export function useDeleteAccount() {
  return useMutation({
    mutationFn: async () => {
      const { error } = await supabase.rpc('delete_my_account');
      if (error) throw error;
      // The account no longer exists, so there is nothing on the server to sign out of.
      // scope: 'local' clears only this browser's saved session. That fires SIGNED_OUT, which
      // empties the cache and sends the app back to sign-in (see auth.tsx and _layout.tsx).
      const { error: signOutError } = await supabase.auth.signOut({ scope: 'local' });
      if (signOutError) throw signOutError;
    },
  });
}

/** The group where you're the only admin (so deleting your account would be refused),
 *  or null. Asked fresh each time the Delete account dialog opens (`enabled`). */
export function useSoleAdminGroup(enabled: boolean) {
  const { session } = useAuth();
  const userId = session?.user.id;
  return useQuery({
    queryKey: ['sole-admin-group', userId],
    enabled: enabled && !!userId,
    staleTime: 0,
    queryFn: async () => {
      const { data, error } = await supabase.rpc('my_sole_admin_group');
      if (error) throw error;
      return data;
    },
  });
}
