"use client";

import * as React from "react";
import type { GroupSettings } from "@/lib/supabase/database.types";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui";
import { InviteAndMembersTab } from "./InviteAndMembersTab";
import { GroupDefaultsTab } from "./GroupDefaultsTab";
import { VenuesTab } from "./VenuesTab";
import { SeasonsTab } from "./SeasonsTab";
import type { AdminMemberItem, SeasonRow, VenueRow } from "./types";

export interface AdminPanelClientProps {
  groupName: string;
  inviteCode: string;
  signupsEnabled: boolean;
  settings: GroupSettings;
  currentMemberId: string;
  isOwner: boolean;
  members: AdminMemberItem[];
  venues: VenueRow[];
  seasons: SeasonRow[];
}

export function AdminPanelClient({
  groupName,
  inviteCode,
  signupsEnabled,
  settings,
  currentMemberId,
  isOwner,
  members,
  venues,
  seasons,
}: AdminPanelClientProps) {
  return (
    <Tabs defaultValue="members">
      <TabsList fullWidth>
        <TabsTrigger value="members" count={members.length}>
          Üyeler & Davet
        </TabsTrigger>
        <TabsTrigger value="defaults">Varsayılanlar</TabsTrigger>
        <TabsTrigger value="venues" count={venues.length}>
          Sahalar
        </TabsTrigger>
        <TabsTrigger value="seasons" count={seasons.length}>
          Sezonlar
        </TabsTrigger>
      </TabsList>

      <TabsContent value="members">
        <InviteAndMembersTab
          groupName={groupName}
          inviteCode={inviteCode}
          signupsEnabled={signupsEnabled}
          currentMemberId={currentMemberId}
          isOwner={isOwner}
          members={members}
        />
      </TabsContent>

      <TabsContent value="defaults">
        <GroupDefaultsTab
          initialGroupName={groupName}
          initialSettings={settings}
          venues={venues}
        />
      </TabsContent>

      <TabsContent value="venues">
        <VenuesTab
          venues={venues}
          defaultVenueId={settings.default_venue_id}
        />
      </TabsContent>

      <TabsContent value="seasons">
        <SeasonsTab seasons={seasons} />
      </TabsContent>
    </Tabs>
  );
}
