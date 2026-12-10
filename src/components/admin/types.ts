import type {
  Database,
  MemberRole,
  PlayerPosition,
} from "@/lib/supabase/database.types";

export type VenueRow = Database["public"]["Tables"]["venues"]["Row"];
export type SeasonRow = Database["public"]["Tables"]["seasons"]["Row"];

export interface AdminMemberItem {
  id: string;
  user_id: string | null;
  is_guest: boolean;
  display_name: string;
  username: string | null;
  avatar_url: string | null;
  primary_position: PlayerPosition;
  shirt_number: number | null;
  role: MemberRole;
  joined_at: string;
}
