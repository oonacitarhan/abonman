import {
  admin,
  clientForRequest,
  guard,
  readJsonBody,
  replyError,
  serve,
  unavailable,
} from "../_shared/auth.ts";
import { z } from "npm:zod@4.6.7";

const internalDomain = "username.abonman.invalid";
const signupSchema = z.object({
  displayName: z.string().trim().min(2, "Ad soyad en az 2 karakter olmalıdır.")
    .max(50, "Ad soyad en fazla 50 karakter olabilir."),
  username: z.string().trim().toLowerCase().refine(
    (value) => value === "" || /^[a-z0-9._-]{3,32}$/.test(value),
    "Kullanıcı adı 3-32 karakter olmalı; sadece harf, rakam, nokta, tire ve alt çizgi kullanılabilir.",
  ).default(""),
  email: z.string().trim().toLowerCase().refine(
    (value) =>
      value === "" || (
        z.email().safeParse(value).success &&
        !value.endsWith(`@${internalDomain}`)
      ),
    "Geçerli bir e-posta adresi gir.",
  ).default(""),
  password: z.string().min(6, "Şifre en az 6 karakter olmalıdır.")
    .refine(
      (value) => new TextEncoder().encode(value).length <= 72,
      "Daha kısa bir şifre seç.",
    ),
  groupName: z.string().trim().min(2, "Grup adı en az iki karakter olmalı.")
    .max(48, "Grup adı en fazla 48 karakter olabilir.").optional(),
  inviteCode: z.string().trim().toUpperCase().max(64).default(""),
}).refine((input) => Boolean(input.username || input.email), {
  message: "Kullanıcı adı veya e-posta adresinden en az birini gir.",
}).refine((input) => !(input.groupName && input.inviteCode), {
  message: "Aynı anda hem yeni grup kurup hem davet kodu kullanamazsın.",
});

const denied = () => replyError("Kayıt isteği doğrulanamadı.", 403);

serve(async (request) => {
  const blocked = await guard(request, "register");
  if (blocked) return blocked;

  const rawBody = await readJsonBody(request);
  if (!rawBody.ok) return rawBody.response;

  const parsed = signupSchema.safeParse(rawBody.data);
  if (!parsed.success) {
    return replyError(
      parsed.error.issues[0]?.message ?? "Form bilgilerini kontrol et.",
    );
  }
  const { displayName, username, email, password, inviteCode, groupName } =
    parsed.data;

  // An account may start without a group and join later with an invitation.
  if (!groupName && inviteCode) {
    const { data: group, error: groupError } = await admin.rpc(
      "rpc_check_group_status",
      {
        p_invite_code: inviteCode || null,
      },
    );
    if (groupError || !group) return unavailable();
    if (group.requires_bootstrap) {
      return replyError("Davet kodu geçersiz.", 403);
    }
    if (!group.invite_valid) {
      return replyError("Gruba katılmak için geçerli bir davet kodu gir.", 403);
    }
    if (!group.signups_enabled) {
      return replyError("Üye alımı şu an yönetici tarafından kapatıldı.", 403);
    }
  }

  if (username) {
    const { data: existing, error } = await admin.from("profiles").select("id")
      .eq("username", username).maybeSingle();
    if (error) return unavailable();
    if (existing) {
      return replyError("Bu kullanıcı adı zaten kullanılıyor.", 409);
    }
  }

  const authEmail = email || `${crypto.randomUUID()}@${internalDomain}`;
  const { data: account, error: creationError } = await admin.auth.admin
    .createUser({
      email: authEmail,
      password,
      email_confirm: true,
      app_metadata: { abonman_username_only: !email },
      user_metadata: {
        display_name: displayName,
        ...(username ? { username } : {}),
      },
    });
  if (creationError || !account.user) {
    if (
      creationError?.code === "email_exists" ||
      creationError?.code === "user_already_exists"
    ) {
      return replyError("Bu e-posta adresi zaten kullanılıyor.", 409);
    }
    if (creationError?.code === "weak_password") {
      return replyError("Daha güçlü bir şifre seç.");
    }
    return unavailable();
  }

  const cleanupAccount = () =>
    admin.auth.admin.deleteUser(account.user.id).catch(() => {});

  const client = clientForRequest();
  const { data: signedIn, error: signInError } = await client.auth
    .signInWithPassword({ email: authEmail, password });
  if (signInError || !signedIn.session) {
    await cleanupAccount();
    return unavailable();
  }

  if (!inviteCode && username) {
    // The profile trigger skips a username taken after the check above.
    const { data: profile, error } = await admin.from("profiles")
      .select("username").eq("id", account.user.id).maybeSingle();
    if (error) {
      await cleanupAccount();
      return unavailable();
    }
    if (profile?.username !== username) {
      await cleanupAccount();
      return replyError("Bu kullanıcı adı zaten kullanılıyor.", 409);
    }
  }

  const { data: membership, error: joinError } = groupName
    ? await client.rpc("rpc_create_group", { p_name: groupName })
    : inviteCode
    ? await client.rpc("rpc_bootstrap_or_join_group", {
      p_invite_code: inviteCode,
      p_display_name: displayName,
      p_username: username || null,
    })
    : { data: { status: "no_group" }, error: null };
  if (joinError || !membership) {
    // Always remove the newly created auth.users row on any post-creation failure.
    await cleanupAccount();
    if (joinError?.code === "P0001" || joinError?.code === "23505") {
      return joinError.message.toLocaleLowerCase("tr-TR").includes(
          "kullanıcı adı",
        )
        ? replyError("Bu kullanıcı adı zaten kullanılıyor.", 409)
        : denied();
    }
    return unavailable();
  }

  return Response.json({
    session: {
      access_token: signedIn.session.access_token,
      refresh_token: signedIn.session.refresh_token,
    },
    status: membership.status,
  }, { headers: { "Cache-Control": "no-store" } });
});
