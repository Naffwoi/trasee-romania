<script lang="ts">
    import { Tag } from "#lib/models/tag.ts";
    import type { Trail } from "#lib/models/trail.ts";
    import { tags_index } from "#lib/stores/tag_store.ts";
    import { show_toast } from "#lib/stores/toast_store.svelte.ts";
    import { trails_update_metadata } from "#lib/stores/trail_store.ts";
    import { normalizeNewTagName } from "#lib/util/tag_name.ts";
    import { _ } from "svelte-i18n";
    import Button from "../../base/button.svelte";
    import Combobox, { type ComboboxItem } from "../../base/combobox.svelte";
    import Editor from "../../base/lazy_editor.svelte";

    interface Props {
        trail: Trail;
        field: "tags" | "name" | "description";
        editing: boolean;
        mode?: "overview" | "map" | "list";
        onSaved?: () => void;
    }

    let {
        trail = $bindable(),
        field,
        editing = $bindable(),
        mode = "map",
        onSaved,
    }: Props = $props();

    let metadataSaving: boolean = $state(false);
    let nameDraft: string = $state("");
    let descriptionDraft: string = $state("");
    let tagDraftItems: ComboboxItem[] = $state([]);
    let tagItems: ComboboxItem[] = $state([]);

    function cloneTrail(value: Trail): Trail {
        return JSON.parse(JSON.stringify(value));
    }

    function mergeTrailUpdate(previousTrail: Trail, updatedTrail: Trail): Trail {
        return {
            ...previousTrail,
            ...updatedTrail,
            expand: {
                ...previousTrail.expand,
                ...updatedTrail.expand,
                author: previousTrail.expand?.author,
                trail_like_via_trail:
                    previousTrail.expand?.trail_like_via_trail,
            },
        };
    }

    async function saveTrailMetadata(update: (nextTrail: Trail) => void) {
        if (metadataSaving) {
            return false;
        }

        metadataSaving = true;
        const oldTrail = cloneTrail(trail);
        const nextTrail = cloneTrail(trail);
        nextTrail.expand ??= {};
        nextTrail.tags = [...(trail.tags ?? [])];
        update(nextTrail);
        const tagsChanged =
            JSON.stringify(nextTrail.expand?.tags ?? []) !==
            JSON.stringify(oldTrail.expand?.tags ?? []);

        try {
            const updatedTrail = await trails_update_metadata(oldTrail, {
                name:
                    nextTrail.name !== oldTrail.name
                        ? nextTrail.name
                        : undefined,
                description:
                    nextTrail.description !== oldTrail.description
                        ? nextTrail.description
                        : undefined,
                expand: tagsChanged ? { tags: nextTrail.expand?.tags } : undefined,
            });
            trail = mergeTrailUpdate(trail, updatedTrail);
            show_toast({
                icon: "check",
                type: "success",
                text: $_("trail-saved-successfully"),
            });
            return true;
        } catch (e) {
            console.error(e);
            show_toast({
                icon: "close",
                type: "error",
                text: $_("error-saving-trail"),
            });
            return false;
        } finally {
            metadataSaving = false;
        }
    }

    export function start() {
        if (field === "name") {
            nameDraft = trail.name;
        } else if (field === "description") {
            descriptionDraft = trail.description ?? "";
        } else {
            tagDraftItems =
                trail.expand?.tags?.map((tag) => ({
                    text: tag.name,
                    value: tag,
                })) ?? [];
        }
        editing = true;
    }

    async function searchTags(q: string) {
        const result = await tags_index(q);
        tagItems = result.items.map((tag) => ({
            text: tag.name,
            value: tag,
        }));
    }

    async function saveNameEdit() {
        const name = nameDraft.trim();
        if (!name) {
            return;
        }
        const saved = await saveTrailMetadata((nextTrail) => {
            nextTrail.name = name;
        });
        editing = !saved;
    }

    async function saveDescriptionEdit() {
        const saved = await saveTrailMetadata((nextTrail) => {
            nextTrail.description = descriptionDraft;
        });
        editing = !saved;
        if (saved) {
            onSaved?.();
        }
    }

    async function saveTagsEdit() {
        const saved = await saveTrailMetadata((nextTrail) => {
            nextTrail.expand!.tags = tagDraftItems.map((item) =>
                item.value ? item.value : new Tag(item.text),
            );
        });
        editing = !saved;
    }
</script>

{#if editing}
    {#if field === "tags"}
        <div class="flex-1">
            <Combobox
                bind:value={tagDraftItems}
                normalizeNewItemText={normalizeNewTagName}
                onupdate={searchTags}
                items={tagItems}
                placeholder={`${$_("tags")}...`}
                multiple
                chips
            ></Combobox>
            <div class="flex gap-2 mt-3">
                <button
                    class="btn-secondary"
                    type="button"
                    disabled={metadataSaving}
                    onclick={() => (editing = false)}
                    >{$_("cancel")}</button
                >
                <Button
                    primary
                    type="button"
                    loading={metadataSaving}
                    onclick={saveTagsEdit}>{$_("save")}</Button
                >
            </div>
        </div>
    {:else if field === "name"}
        <div class="flex flex-col gap-3 mb-3">
            <input
                class="{mode == 'map'
                    ? 'text-4xl'
                    : 'text-5xl'} font-extrabold tracking-[-0.02em] bg-input-background border border-input-border rounded-xl px-3 py-2 focus:outline-none focus:border-input-border-focus"
                bind:value={nameDraft}
                disabled={metadataSaving}
                aria-label={$_("name")}
                onkeydown={(e) => {
                    if (e.key === "Enter") {
                        void saveNameEdit();
                    } else if (e.key === "Escape") {
                        editing = false;
                    }
                }}
            />
            <div class="flex gap-2">
                <button
                    class="btn-secondary"
                    type="button"
                    disabled={metadataSaving}
                    onclick={() => (editing = false)}
                    >{$_("cancel")}</button
                >
                <Button
                    primary
                    type="button"
                    loading={metadataSaving}
                    disabled={!nameDraft.trim()}
                    onclick={saveNameEdit}>{$_("save")}</Button
                >
            </div>
        </div>
    {:else}
        <div class="mb-6">
            <Editor
                extraClasses="min-h-24"
                bind:value={descriptionDraft}
            ></Editor>
            <div class="flex gap-2 mt-3">
                <button
                    class="btn-secondary"
                    type="button"
                    disabled={metadataSaving}
                    onclick={() => (editing = false)}
                    >{$_("cancel")}</button
                >
                <Button
                    primary
                    type="button"
                    loading={metadataSaving}
                    onclick={saveDescriptionEdit}>{$_("save")}</Button
                >
            </div>
        </div>
    {/if}
{/if}
