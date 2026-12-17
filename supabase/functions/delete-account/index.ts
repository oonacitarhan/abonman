import {
  admin,
  clientForRequest,
  guard,
  limited,
  readJsonBody,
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

  const userBlocked = await limited("delete:" + user.id, 5);
  if (userBlocked) return userBlocked;

  const parsed = await readJsonBody(request);
  if (!parsed.ok) return parsed.response;
  const body = parsed.data;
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

  // Fast read-only pre-check for a clear 400 error; the DB BEFORE DELETE
  // trigger enforces the exact same invariant atomically under row locks.
  const { data: owners, error } = await admin.from("group_members").select(
    "group_id",
  ).eq("user_id", user.id).eq("role", "owner");
  if (error) return unavailable();
  if (owners.length) {
    const { data: others, error: othersError } = await admin.from(
      "group_members",
    ).select("id")
      .in("group_id", owners.map((o) => o.group_id))
      .not("user_id", "is", null)
      .neq("user_id", user.id)
      .is("merged_into_member_id", null)
      .limit(1);
    if (othersError) return unavailable();
    if (others.length) {
      return replyError(
        "Önce gruplarındaki kuruculuğu başka bir üyeye devret.",
      );
    }
  }

  // Perform atomic DB deletion FIRST (triggers sole-owner check, cancels
  // upcoming registrations with FIFO promotion, and resets admin roles).
  const deleted = await admin.auth.admin.deleteUser(user.id);
  if (deleted.error) {
    if (deleted.error.message?.toLocaleLowerCase("tr-TR").includes("devret")) {
      return replyError(
        "Önce gruplarındaki kuruculuğu başka bir üyeye devret.",
      );
    }
    return unavailable();
  }

  // Remove stored avatar files ONLY AFTER auth.users deletion has committed.
  const bucket = admin.storage.from("player-avatars");
  for (;;) {
    const { data: files, error: listError } = await bucket.list(user.id, {
      limit: 100,
    });
    if (listError || !files?.length) break;
    const { error: removeError } = await bucket.remove(
      files.map((f) => user.id + "/" + f.name),
    );
    if (removeError) break;
  }

  return Response.json({ ok: true }, {
    headers: { "Cache-Control": "no-store" },
  });
});
