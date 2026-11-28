<script lang="ts">
    import { refreshAll } from "$app/navigation";
    import Button from "#lib/components/base/button.svelte";
    import Modal from "#lib/components/base/modal.svelte";
    import Select, { type SelectItem } from "#lib/components/base/select.svelte";
    import TextField from "#lib/components/base/text_field.svelte";
    import ApiTokenModal from "#lib/components/settings/api_token_modal.svelte";
    import ApiTokenSuccessModal from "#lib/components/settings/api_token_success_modal.svelte";
    import EmailModal from "#lib/components/settings/email_modal.svelte";
    import PasswordModal from "#lib/components/settings/password_modal.svelte";
    import type { APIToken } from "#lib/models/api_token.ts";
    import {
        api_tokens_create,
        api_tokens_delete,
    } from "#lib/stores/api_token_store.ts";
    import { show_toast } from "#lib/stores/toast_store.svelte.ts";
    import {
        currentUser,
        logout,
        users_update,
        users_update_email,
    } from "#lib/stores/user_store.ts";
    import { saveAs } from "#lib/util/file_util.ts";
    import { untrack } from "svelte";
    import { _, locale } from "svelte-i18n";
    import type { ConnectedDevice } from "./+page";
    import {
        buildEmergencyPayload,
        buildProfilePatchPayload,
        formatDeviceLastUsed,
        formatDevicePlatform,
        initialAccountLanguage,
        isDeleteReauthRequired,
        reauthenticateForDelete,
        recordEmergencyDataConsent,
        resolveDeleteAccountErrorKey,
        revokeConnectedDevice,
        revokeOtherConnectedDevices,
    } from "./account_settings_helpers";

    let { data } = $props();

    let emailModal: EmailModal = $state()!;
    let passwordModal: PasswordModal = $state()!;
    let tokenModal: ApiTokenModal = $state()!;
    let tokenSuccessModal: ApiTokenSuccessModal = $state()!;
    let deleteModal: Modal = $state()!;

    let tokenLoading: boolean = $state(false);
    let rawAPIToken: string | null = $state(null);

    // Profile state
    let displayName: string = $state(
        untrack(() => data.account?.display_name ?? $currentUser?.name ?? ""),
    );
    let phone: string = $state(untrack(() => data.account?.phone ?? ""));
    let city: string = $state(untrack(() => data.account?.city ?? ""));
    let accountLanguage: string = $state(
        untrack(() => initialAccountLanguage(data.account)),
    );
    let experienceLevel: string = $state(
        untrack(() => data.account?.experience_level ?? ""),
    );
    let profileSaving: boolean = $state(false);

    // Emergency contact state
    let emergencyName: string = $state(untrack(() => data.emergency?.name ?? ""));
    let emergencyPhone: string = $state(untrack(() => data.emergency?.phone ?? ""));
    let emergencyRelation: string = $state(
        untrack(() => data.emergency?.relation ?? ""),
    );
    let medicalNotes: string = $state(
        untrack(() => data.emergency?.medical_notes ?? ""),
    );
    const initialEmergencyConsent = untrack(() =>
        (data.consents ?? []).some(
            (consent) => consent.document === "emergency_data",
        ),
    );
    let hasEmergencyConsent: boolean = $state(initialEmergencyConsent);
    let emergencyConsentChecked: boolean = $state(initialEmergencyConsent);
    let consentSaving: boolean = $state(false);
    let emergencySaving: boolean = $state(false);

    // Export state
    let exportingData: boolean = $state(false);

    // Connected devices state
    let devices: ConnectedDevice[] = $state(untrack(() => data.devices ?? []));
    let revokingDeviceId: string | null = $state(null);
    let revokingOtherDevices: boolean = $state(false);

    // Delete account state
    let deletePassword: string = $state("");
    let deleteError: string = $state("");
    let deleteNeedsReauth: boolean = $state(false);
    let deletingAccount: boolean = $state(false);

    let languageOptions: SelectItem[] = $derived([
        { text: $_("account-language-not-set"), value: "" },
        { text: "Română", value: "ro" },
        { text: "English", value: "en" },
    ]);

    let experienceOptions: SelectItem[] = $derived([
        { text: $_("account-experience-none"), value: "" },
        { text: $_("account-experience-beginner"), value: "beginner" },
        { text: $_("account-experience-intermediate"), value: "intermediate" },
        { text: $_("account-experience-advanced"), value: "advanced" },
    ]);

    async function saveProfile(e: SubmitEvent) {
        e.preventDefault();
        if (data.accountError) {
            return;
        }
        profileSaving = true;
        try {
            const payload = buildProfilePatchPayload({
                displayName,
                phone,
                city,
                language: accountLanguage,
                experienceLevel,
            });

            const res = await fetch("/api/v1/account", {
                method: "PATCH",
                headers: { "Content-Type": "application/json" },
                body: JSON.stringify(payload),
            });
            if (!res.ok) {
                throw new Error("profile_save_failed");
            }
            const updated = await res.json();
            displayName = updated.display_name ?? displayName;
            phone = updated.phone ?? phone;
            city = updated.city ?? city;
            accountLanguage = initialAccountLanguage(updated);
            experienceLevel = updated.experience_level ?? "";

            show_toast({
                text: $_("settings-saved"),
                icon: "check",
                type: "success",
            });
        } catch {
            show_toast({
                text: $_("account-profile-save-error"),
                icon: "close",
                type: "error",
            });
        } finally {
            profileSaving = false;
        }
    }

    async function handleEmergencyConsentChange(e: Event) {
        if (data.emergencyError) {
            return;
        }
        const input = e.currentTarget as HTMLInputElement;
        const checked = input.checked;
        if (!checked) {
            emergencyConsentChecked = false;
            return;
        }
        if (hasEmergencyConsent) {
            emergencyConsentChecked = true;
            return;
        }

        consentSaving = true;
        try {
            const res = await recordEmergencyDataConsent();
            if (!res.ok) {
                throw new Error("consent_failed");
            }
            hasEmergencyConsent = true;
            emergencyConsentChecked = true;
            show_toast({
                text: $_("account-emergency-consent-saved"),
                icon: "check",
                type: "success",
            });
        } catch {
            emergencyConsentChecked = false;
            show_toast({
                text: $_("account-emergency-consent-error"),
                icon: "close",
                type: "error",
            });
        } finally {
            consentSaving = false;
        }
    }

    async function saveEmergencyContact(e: SubmitEvent) {
        e.preventDefault();
        if (data.emergencyError) {
            return;
        }
        if (!emergencyName.trim() || !emergencyPhone.trim()) {
            show_toast({
                text: $_("account-emergency-required"),
                icon: "close",
                type: "error",
            });
            return;
        }

        emergencySaving = true;
        try {
            const payload = buildEmergencyPayload({
                name: emergencyName,
                phone: emergencyPhone,
                relation: emergencyRelation,
                medicalNotes,
                hasEmergencyConsent,
            });

            const res = await fetch("/api/v1/account/emergency", {
                method: "PUT",
                headers: { "Content-Type": "application/json" },
                body: JSON.stringify(payload),
            });
            if (res.status === 409) {
                show_toast({
                    text: $_("account-emergency-consent-required"),
                    icon: "close",
                    type: "error",
                });
                return;
            }
            if (!res.ok) {
                throw new Error("emergency_save_failed");
            }
            const saved = await res.json();
            emergencyName = saved.name ?? emergencyName;
            emergencyPhone = saved.phone ?? emergencyPhone;
            emergencyRelation = saved.relation ?? emergencyRelation;
            if (typeof saved.medical_notes === "string") {
                medicalNotes = saved.medical_notes;
            }

            show_toast({
                text: $_("settings-saved"),
                icon: "check",
                type: "success",
            });
        } catch {
            show_toast({
                text: $_("account-emergency-save-error"),
                icon: "close",
                type: "error",
            });
        } finally {
            emergencySaving = false;
        }
    }

    async function downloadMyData() {
        exportingData = true;
        try {
            const res = await fetch("/api/v1/account/export", {
                method: "GET",
            });
            if (!res.ok) {
                throw new Error("export_failed");
            }
            const blob = await res.blob();
            const disposition = res.headers.get("Content-Disposition") ?? "";
            const match = disposition.match(/filename="?([^";]+)"?/i);
            const filename = match?.[1] || "trasee-romania-date.zip";
            saveAs(blob, filename);
        } catch {
            show_toast({
                text: $_("account-export-error"),
                icon: "close",
                type: "error",
            });
        } finally {
            exportingData = false;
        }
    }

    function openDeleteModal() {
        deletePassword = "";
        deleteError = "";
        deleteNeedsReauth = false;
        deleteModal.openModal();
    }

    async function handleDeleteReauth() {
        deleteModal.closeModal();
        await reauthenticateForDelete({
            logout,
            clearUser: () => currentUser.set(null),
            navigate: (url) => window.location.assign(url),
        });
    }

    async function confirmDeleteAccount(e: SubmitEvent) {
        e.preventDefault();

        deletingAccount = true;
        deleteError = "";
        deleteNeedsReauth = false;
        try {
            const res = await fetch("/api/v1/account/delete", {
                method: "POST",
                headers: { "Content-Type": "application/json" },
                body: JSON.stringify({ password: deletePassword }),
            });
            if (res.status === 202 || res.ok) {
                deleteModal.closeModal();
                await logout();
                currentUser.set(null);
                window.location.assign("/");
                return;
            }
            let body: unknown = null;
            try {
                body = await res.json();
            } catch {
                body = null;
            }
            deleteNeedsReauth = isDeleteReauthRequired(res.status, body);
            deleteError = $_(
                resolveDeleteAccountErrorKey(
                    res.status,
                    body,
                    deletePassword.length > 0,
                ),
            );
        } catch {
            deleteError = $_("account-delete-network-error");
        } finally {
            deletingAccount = false;
        }
    }

    async function updateEmail(email: string, currentPassword: string) {
        try {
            await users_update_email($currentUser!.id!, email, currentPassword);
            show_toast({
                text: $_("email-updated"),
                icon: "check",
                type: "success",
            });
        } catch (e) {
            show_toast({
                text: $_("error-updating-email"),
                icon: "close",
                type: "error",
            });
        }
    }

    async function updatePassword(payload: {
        oldPassword: string;
        password: string;
        passwordConfirm: string;
    }) {
        try {
            await users_update({ ...$currentUser!, ...payload });
            show_toast({
                text: $_("password-updated"),
                icon: "check",
                type: "success",
            });
        } catch (e) {
            show_toast({
                text: $_("error-updating-password"),
                icon: "close",
                type: "error",
            });
        }
    }

    async function generateAPIToken(token: APIToken) {
        try {
            tokenLoading = true;
            const tokenResponse = await api_tokens_create(token);
            rawAPIToken = tokenResponse.rawToken;
            tokenSuccessModal.openModal();
            await refreshAll();
        } catch (e) {
            show_toast({
                text: $_("error-generating-token"),
                icon: "close",
                type: "error",
            });
        } finally {
            tokenLoading = false;
        }
    }

    async function deleteAPIToken(token: APIToken) {
        try {
            await api_tokens_delete(token);
            await refreshAll();
        } catch (e) {
            show_toast({
                text: $_("error-deleting-token"),
                icon: "close",
                type: "error",
            });
        }
    }

    async function handleRevokeDevice(deviceId: string) {
        revokingDeviceId = deviceId;
        try {
            const res = await revokeConnectedDevice(deviceId);
            if (!res.ok) {
                throw new Error("revoke_device_failed");
            }
            devices = devices.filter((d) => d.id !== deviceId);
            show_toast({
                text: $_("account-devices-revoked-toast"),
                icon: "check",
                type: "success",
            });
        } catch {
            show_toast({
                text: $_("account-devices-revoke-error"),
                icon: "close",
                type: "error",
            });
        } finally {
            revokingDeviceId = null;
        }
    }

    async function handleRevokeOtherDevices() {
        revokingOtherDevices = true;
        try {
            const res = await revokeOtherConnectedDevices();
            if (!res.ok) {
                throw new Error("revoke_others_failed");
            }
            devices = devices.filter((d) => d.current);
            show_toast({
                text: $_("account-devices-revoked-others-toast"),
                icon: "check",
                type: "success",
            });
        } catch {
            show_toast({
                text: $_("account-devices-revoke-error"),
                icon: "close",
                type: "error",
            });
        } finally {
            revokingOtherDevices = false;
        }
    }
</script>

<svelte:head>
    <title>{$_("settings")} | hiiko</title>
</svelte:head>
{#if $currentUser}
    <h2 class="text-2xl font-semibold">{$_("my-account")}</h2>
    <hr class="mt-4 mb-6 border-input-border" />
    <div class="space-y-10">
        <!-- Profile section -->
        <section class="space-y-4">
            <h4 class="text-xl font-medium">
                {$_("account-profile-title")}
            </h4>
            {#if data.accountError}
                <div
                    role="alert"
                    class="rounded-lg border border-red-400/60 bg-red-50 dark:bg-red-950/30 px-4 py-3 text-sm text-red-900 dark:text-red-200"
                >
                    {$_("account-profile-load-error")}
                </div>
            {/if}
            <form
                class="grid grid-cols-1 md:grid-cols-2 gap-4"
                onsubmit={saveProfile}
            >
                <TextField
                    name="display_name"
                    label={$_("name")}
                    bind:value={displayName}
                ></TextField>
                <TextField
                    name="phone"
                    label={$_("account-phone")}
                    bind:value={phone}
                ></TextField>
                <TextField
                    name="city"
                    label={$_("account-city")}
                    bind:value={city}
                ></TextField>
                <Select
                    name="language"
                    label={$_("language")}
                    items={languageOptions}
                    bind:value={accountLanguage}
                    fullWidth
                ></Select>
                <div class="md:col-span-2">
                    <Select
                        name="experience_level"
                        label={$_("account-experience-level")}
                        items={experienceOptions}
                        bind:value={experienceLevel}
                        fullWidth
                    ></Select>
                </div>
                <div class="md:col-span-2">
                    <Button
                        id="save-profile"
                        type="submit"
                        primary
                        disabled={data.accountError}
                        loading={profileSaving}>{$_("save")}</Button
                    >
                </div>
            </form>
        </section>

        <hr class="border-input-border" />

        <!-- Emergency contact section -->
        <section class="space-y-4">
            <h4 class="text-xl font-medium">
                {$_("account-emergency-title")}
            </h4>
            {#if data.emergencyError}
                <div
                    role="alert"
                    class="rounded-lg border border-red-400/60 bg-red-50 dark:bg-red-950/30 px-4 py-3 text-sm text-red-900 dark:text-red-200"
                >
                    {$_("account-emergency-load-error")}
                </div>
            {/if}
            <form class="space-y-4" onsubmit={saveEmergencyContact}>
                <div class="grid grid-cols-1 md:grid-cols-2 gap-4">
                    <TextField
                        name="emergency_name"
                        label={$_("account-emergency-name")}
                        bind:value={emergencyName}
                    ></TextField>
                    <TextField
                        name="emergency_phone"
                        label={$_("account-emergency-phone")}
                        bind:value={emergencyPhone}
                    ></TextField>
                    <div class="md:col-span-2">
                        <TextField
                            name="emergency_relation"
                            label={$_("account-emergency-relation")}
                            bind:value={emergencyRelation}
                        ></TextField>
                    </div>
                </div>

                <div class="space-y-1">
                    <label class="flex items-start gap-2 text-sm cursor-pointer">
                        <input
                            id="emergency-data-consent"
                            type="checkbox"
                            class="mt-1 h-4 w-4 accent-primary"
                            checked={emergencyConsentChecked}
                            disabled={consentSaving || data.emergencyError}
                            onchange={handleEmergencyConsentChange}
                        />
                        <span>
                            {$_("account-emergency-consent-label")}
                        </span>
                    </label>
                    {#if hasEmergencyConsent}
                        <p class="text-xs text-gray-500 pl-6">
                            {$_("account-emergency-consent-note")}
                        </p>
                    {/if}
                </div>

                <div>
                    <label
                        for="medical_notes"
                        class="block text-sm font-medium mb-1"
                    >
                        {$_("account-emergency-medical-notes")}
                    </label>
                    <textarea
                        id="medical_notes"
                        name="medical_notes"
                        rows={3}
                        disabled={!emergencyConsentChecked || consentSaving || data.emergencyError}
                        class="bg-input-background border border-input-border rounded-md p-3 resize-none transition-colors focus:border-input-border-focus focus:outline-none focus:ring-0 w-full disabled:opacity-50 disabled:cursor-not-allowed"
                        bind:value={medicalNotes}
                    ></textarea>
                    {#if !emergencyConsentChecked}
                        <p class="mt-1 text-xs text-gray-500">
                            {$_("account-emergency-medical-notes-hint")}
                        </p>
                    {/if}
                </div>

                <Button
                    id="save-emergency"
                    type="submit"
                    primary
                    disabled={data.emergencyError}
                    loading={emergencySaving}>{$_("save")}</Button
                >
            </form>
        </section>

        <hr class="border-input-border" />

        <!-- Login details -->
        <section class="space-y-4">
            <h4 class="text-xl font-medium">{$_("login-details")}</h4>
            <div class="flex flex-wrap gap-3">
                <button
                    class="btn-secondary"
                    onclick={() => emailModal.openModal()}
                    >{$_("change-email")}</button
                >
                <button
                    class="btn-secondary"
                    onclick={() => passwordModal.openModal()}
                    >{$_("change-password")}</button
                >
            </div>
        </section>

        <hr class="border-input-border" />

        <!-- Connected devices -->
        <section class="space-y-4">
            <div class="flex flex-wrap justify-between items-center gap-3">
                <h4 class="text-xl font-medium">
                    {$_("account-devices-title")}
                </h4>
                {#if devices.length > 0}
                    <Button
                        id="revoke-other-devices"
                        secondary
                        disabled={!devices.some((d) => !d.current)}
                        loading={revokingOtherDevices}
                        onclick={handleRevokeOtherDevices}
                    >
                        {$_("account-devices-revoke-others")}
                    </Button>
                {/if}
            </div>
            <p class="text-sm text-gray-500">
                {$_("account-devices-hint")}
            </p>
            {#if data.devicesError}
                <div
                    role="alert"
                    class="rounded-lg border border-red-400/60 bg-red-50 dark:bg-red-950/30 px-4 py-3 text-sm text-red-900 dark:text-red-200"
                >
                    {$_("account-devices-load-error")}
                </div>
            {:else if devices.length === 0}
                <p class="text-center pt-4 pb-2 text-gray-500">
                    {$_("account-devices-empty")}
                </p>
            {:else}
                <ul class="border border-input-border rounded-xl divide-y divide-input-border">
                    {#each devices as device (device.id)}
                        <li class="flex items-center justify-between gap-4 p-4">
                            <div class="min-w-0 space-y-1">
                                <div class="flex flex-wrap items-center gap-2">
                                    <span class="font-medium truncate">
                                        {device.name || $_("account-devices-unnamed")}
                                    </span>
                                    <span class="text-xs px-2 py-0.5 rounded bg-secondary-hover">
                                        {formatDevicePlatform(device.platform)}
                                    </span>
                                    {#if device.current}
                                        <span class="text-xs font-medium px-2 py-0.5 rounded bg-primary/15 text-primary">
                                            {$_("account-devices-current")}
                                        </span>
                                    {/if}
                                </div>
                                <p class="text-xs text-gray-500">
                                    {$_("account-devices-last-used", {
                                        values: {
                                            date: formatDeviceLastUsed(
                                                device.last_used_at || device.created,
                                                $locale,
                                            ),
                                        },
                                    })}
                                </p>
                            </div>
                            <button
                                type="button"
                                class="btn-icon p-2 rounded-lg"
                                disabled={revokingDeviceId === device.id}
                                onclick={() => handleRevokeDevice(device.id)}
                                aria-label={$_("account-devices-revoke")}
                            >
                                <i class="fa fa-trash"></i>
                            </button>
                        </li>
                    {/each}
                </ul>
            {/if}
        </section>

        <hr class="border-input-border" />

        <!-- API tokens -->
        <section>
            <div class="flex justify-between items-center">
                <h4 class="text-xl font-medium">{$_("api-tokens")}</h4>
                <Button
                    secondary
                    onclick={() => tokenModal.openModal()}
                    loading={tokenLoading}
                    ><i class="fa fa-plus mr-2"></i>
                    {$_("generate-new-token")}</Button
                >
            </div>
            <p class="mt-3">{$_("api-tokens-hint")}</p>
            {#if data.apiTokens.totalItems == 0}
                <p class="text-center pt-8 pb-2 text-gray-500">
                    {$_("no-api-tokens")}
                </p>
            {:else}
                <div
                    class="border border-input-border rounded-xl overflow-clip mt-4"
                >
                    <table class="api-token-table w-full table-auto">
                        <thead class="text-left">
                            <tr class="text-sm bg-secondary-hover">
                                <th>{$_("name")}</th>
                                <th>{$_("expiration")}</th>
                                <th>{$_("last-used")}</th>
                                <th></th>
                            </tr>
                        </thead>
                        <tbody>
                            {#each data.apiTokens.items as token}
                                <tr class="border-t border-input-border">
                                    <td>{token.name}</td>
                                    <td
                                        >{token.expiration
                                            ? new Date(
                                                  token.expiration,
                                              ).toLocaleDateString(undefined, {
                                                  month: "long",
                                                  day: "2-digit",
                                                  year: "numeric",
                                                  timeZone: "UTC",
                                              })
                                            : $_("never")}</td
                                    >
                                    <td
                                        >{token.last_used
                                            ? new Date(
                                                  token.last_used,
                                              ).toLocaleTimeString(undefined, {
                                                  month: "2-digit",
                                                  day: "2-digit",
                                                  year: "numeric",
                                                  hour: "2-digit",
                                                  minute: "2-digit",
                                              })
                                            : "-"}</td
                                    >
                                    <td
                                        ><button
                                            onclick={() =>
                                                deleteAPIToken(token)}
                                            aria-label="delete api token"
                                            ><i class="fa fa-trash"></i></button
                                        ></td
                                    >
                                </tr>
                            {/each}
                        </tbody>
                    </table>
                </div>
            {/if}
        </section>

        <hr class="border-input-border" />

        <!-- Download my data (GDPR export) -->
        <section class="space-y-4">
            <h4 class="text-xl font-medium">
                {$_("account-export-title")}
            </h4>
            <p class="text-sm text-gray-500">
                {$_("account-export-description")}
            </p>
            <Button
                id="download-my-data"
                secondary
                icon="download"
                loading={exportingData}
                onclick={downloadMyData}
            >
                {$_("account-export-button")}
            </Button>
        </section>

        <hr class="border-input-border" />

        <!-- Danger zone -->
        <section class="space-y-4">
            <h4 class="text-xl text-red-400 font-medium">
                {$_("danger-zone")}
            </h4>
            <button
                id="delete-account"
                class="btn-danger"
                onclick={openDeleteModal}>{$_("delete-account")}</button
            >
        </section>
    </div>

    <EmailModal
        email={$currentUser.email}
        onsave={updateEmail}
        bind:this={emailModal}
    ></EmailModal>
    <PasswordModal onsave={updatePassword} bind:this={passwordModal}
    ></PasswordModal>
    <ApiTokenModal onsave={generateAPIToken} bind:this={tokenModal}
    ></ApiTokenModal>
    <ApiTokenSuccessModal bind:token={rawAPIToken} bind:this={tokenSuccessModal}
    ></ApiTokenSuccessModal>
{/if}

<Modal
    id="delete-account-modal"
    size="md:min-w-md"
    title={$_("delete-account")}
    bind:this={deleteModal}
>
    {#snippet content()}
        <form
            id="delete-account-form"
            class="flex flex-col gap-4"
            onsubmit={confirmDeleteAccount}
        >
            <p class="text-sm">
                {$_("account-delete-warning")}
            </p>
            <TextField
                name="delete-account-password"
                type="password"
                label={$_("password")}
                error={deleteNeedsReauth ? "" : deleteError}
                bind:value={deletePassword}
            ></TextField>
            {#if deleteNeedsReauth}
                <div
                    role="alert"
                    class="rounded-lg border border-amber-400/60 bg-amber-50 dark:bg-amber-950/30 px-4 py-3 text-sm text-amber-900 dark:text-amber-200 space-y-3"
                >
                    <p>{deleteError}</p>
                    <button
                        id="reauth-delete-account"
                        type="button"
                        class="btn-primary"
                        onclick={handleDeleteReauth}
                    >
                        {$_("account-delete-sign-in-again")}
                    </button>
                </div>
            {/if}
        </form>
    {/snippet}
    {#snippet footer()}
        <div class="flex items-center gap-4">
            <button
                type="button"
                class="btn-secondary"
                onclick={() => deleteModal.closeModal()}>{$_("cancel")}</button
            >
            <Button
                id="confirm-delete-account"
                type="submit"
                form="delete-account-form"
                extraClasses="btn-danger"
                loading={deletingAccount}>{$_("delete-account")}</Button
            >
        </div>
    {/snippet}
</Modal>

<style>
    .api-token-table th,
    td {
        padding: 16px;
    }
</style>
