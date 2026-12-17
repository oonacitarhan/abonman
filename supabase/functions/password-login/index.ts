import {
  admin,
  clientForRequest,
  clientIp,
  guard,
  invalid,
  limited,
  readJsonBody,
  serve,
  unavailable,
} from "../_shared/auth.ts";

serve(async (request) => {
  const blocked = await guard(request, "login");
  if (blocked) return blocked;

  const parsed = await readJsonBody(request);
  if (!parsed.ok) return parsed.response;
  const body = parsed.data;
  if (
    typeof body?.username !== "string" || typeof body?.password !== "string"
  ) return invalid();

  const username = body.username.trim().toLowerCase();
  if (!/^[a-z0-9._-]{3,32}$/.test(username) || !body.password) return invalid();

  // Key per (ip, username) so an external actor cannot DoS a victim's username.
  const tooMany = await limited(`login:${clientIp(request)}:${username}`, 15);
  if (tooMany) return tooMany;

  const { data: email, error } = await admin.rpc("rpc_resolve_login_email", {
    p_identifier: username,
  });
  if (error) return unavailable();

  const { data } = await clientForRequest().auth.signInWithPassword({
    email: email || crypto.randomUUID() + "@username.abonman.invalid",
    password: body.password,
  });
  if (!email || !data.session) return invalid();

  const { access_token, refresh_token } = data.session;
  return Response.json({ session: { access_token, refresh_token } }, {
    headers: { "Cache-Control": "no-store" },
  });
});
