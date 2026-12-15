import {
  admin,
  clientForRequest,
  guard,
  replyError,
  serve,
  unavailable,
} from "../_shared/auth.ts";

serve(async (request) => {
  const blocked = await guard(request, "delete");
  if (blocked) return blocked;
  const token = request.headers.get("Authorization")?.match(/^Bearer (.+)$/i)
    ?.[1];
  if (!token) return replyError("Önce giriş yap.", 401);
  const { data: { user } } = await admin.auth.getUser(token);
  if (!user?.email) return replyError("Önce giriş yap.", 401);
  const body = await request.json().catch(() => null);
  if (typeof body?.password !== "string" || !body.password) {
    return replyError("Şifreni gir.");
  }
  const client = clientForRequest();
  const { data } = await client.auth.signInWithPassword({
    email: user.email,
    password: body.password,
  });
  if (data.user?.id !== user.id) return replyError("Şifren hatalı.");
  await client.auth.signOut({ scope: "local" });
  const { data: owners, error } = await admin.from("group_members").select(
    "group_id",
  ).eq("user_id", user.id).eq("role", "owner");
  if (error) return unavailable();
  if (owners.length) {
    const { data: others, error } = await admin.from("group_members").select(
      "id",
    )
      .in("group_id", owners.map((o) => o.group_id)).neq("user_id", user.id).is(
        "merged_into_member_id",
        null,
      ).limit(1);
    if (error) return unavailable();
    if (others.length) {
      return replyError(
        "Önce gruplarındaki kuruculuğu başka bir üyeye devret.",
      );
    }
  }
  const bucket = admin.storage.from("player-avatars");
  for (;;) {
    const { data: files, error } = await bucket.list(user.id, { limit: 100 });
    if (error) return unavailable();
    if (!files.length) break;
    if ((await bucket.remove(files.map((f) => user.id + "/" + f.name))).error) {
      return unavailable();
    }
  }
  const deleted = await admin.auth.admin.deleteUser(user.id);
  if (deleted.error) return unavailable();
  return Response.json({ ok: true });
});
