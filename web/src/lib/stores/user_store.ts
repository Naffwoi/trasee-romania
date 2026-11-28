import type { User } from "#lib/models/user.ts";
import { getPb } from "#lib/pocketbase.ts";
import { ensureOk } from "#lib/util/api_util.ts";
import {
    parseConsentRequiredHeader,
    type LegalDocName,
} from "#lib/util/consent_util.ts";
import { type AuthMethodsList } from "pocketbase";
import { get, writable, type Writable } from "svelte/store";

export const currentUser: Writable<User | null> = writable<User | null>()

export async function users_create(user: User) {
    const r = await ensureOk(
        await fetch('/api/v1/user', {
            method: 'PUT',
            body: JSON.stringify({ ...user, passwordConfirm: user.password })
        }),
    );

    const createdUser: User = await r.json();

    return createdUser;
}

export async function users_auth_methods(f: (url: RequestInfo | URL, config?: RequestInit) => Promise<Response> = fetch): Promise<AuthMethodsList> {
    const r = await ensureOk(
        await f('/api/v1/auth/oauth', {
            method: 'GET',
        }),
    );
    return await r.json() as AuthMethodsList;
}


export async function login(user: User): Promise<{ consentRequired: LegalDocName[] }> {
    const pb = getPb();

    const r = await ensureOk(
        await fetch('/api/v1/auth/login', {
            method: 'POST',
            body: JSON.stringify(user),
        }),
    );
    pb.authStore.loadFromCookie(document.cookie)
    return {
        consentRequired: parseConsentRequiredHeader(r.headers.get('X-Consent-Required')),
    };
}

export async function oauth_login(data: { name: string, code: string, codeVerifier: string }): Promise<{ consentRequired: LegalDocName[] }> {
    const r = await ensureOk(
        await fetch('/api/v1/auth/oauth', {
            method: 'POST',
            body: JSON.stringify(data)
        }),
    );
    return {
        consentRequired: parseConsentRequiredHeader(r.headers.get('X-Consent-Required')),
    };
}


export async function logout() {
    const pb = getPb();

    pb.authStore.clear();
}

export async function users_update(user: User | { [K in keyof User]?: User[K] }, avatar?: File) {
    const { email: _email, ...payload } = user as any;
    let r = await ensureOk(
        await fetch('/api/v1/user/' + user.id, {
            method: 'POST',
            body: JSON.stringify(payload)
        }),
    );

    if (avatar) {
        const formData = new FormData();

        formData.append("avatar", avatar);

        r = await ensureOk(
            await fetch(`/api/v1/user/${user.id!}/file`, {
                method: 'POST',
                body: formData,
            }),
        );
    }

    const model: User = await r.json();
    const existing = get(currentUser);
    const merged: User = {
        ...(existing ?? {}),
        ...model,
    } as User;

    if (!(merged as any).actor && (existing as any)?.actor) {
        (merged as any).actor = (existing as any).actor;
    }

    currentUser.set(merged);
}

export async function users_update_email(userId: string, email: string, currentPassword: string) {
    const r = await ensureOk(
        await fetch(`/api/v1/user/${userId}/email`, {
            method: 'POST',
            body: JSON.stringify({ email, currentPassword }),
        }),
    );

    const model: User = await r.json();
    const existing = get(currentUser);
    currentUser.set({ ...(existing ?? {}), ...model } as User);
}

export async function users_reset_password(reset: { email: string }) {
    const r = await ensureOk(
        await fetch('/api/v1/auth/reset', {
            method: 'POST',
            body: JSON.stringify(reset),
        }),
    );

    return await r.json();
}

export async function users_confirm_reset(reset: { password: string, passwordConfirm: string, token: string }) {
    const r = await ensureOk(
        await fetch('/api/v1/auth/confirm-reset', {
            method: 'POST',
            body: JSON.stringify(reset),
        }),
    );

    return await r.json();
}
