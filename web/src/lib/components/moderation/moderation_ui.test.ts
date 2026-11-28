import { render } from "svelte/server";
import { addMessages, init } from "svelte-i18n";
import { beforeAll, beforeEach, describe, expect, it, vi } from "vitest";

vi.mock("$app/state", () => ({
    page: {
        data: {
            user: {
                id: "u-me",
                actor: "actor-me",
                settings: { unit: "metric" },
            },
        },
    },
}));

import CommentCard from "#lib/components/comment/comment_card.svelte";
import FeedCard from "#lib/components/profile/feed_card.svelte";
import type { Comment } from "#lib/models/comment.ts";
import type { FeedItem } from "#lib/models/feed.ts";
import {
    blockedActorIds,
    hiddenTargets,
    moderationTargetKey,
    resetModerationState,
} from "#lib/stores/moderation_store.ts";
import { currentUser } from "#lib/stores/user_store.ts";
import ro from "#lib/i18n/locales/ro.json";

beforeAll(() => {
    addMessages("ro", ro);
    init({ fallbackLocale: "ro", initialLocale: "ro" });
});

beforeEach(() => {
    resetModerationState();
    currentUser.set({
        id: "u-me",
        actor: "actor-me",
        username: "ion",
    } as never);
});

function sampleComment(id: string, author: string, text: string): Comment {
    return {
        id,
        text,
        author,
        trail: "t-1",
        created: new Date().toISOString(),
        updated: new Date().toISOString(),
        expand: {
            author: {
                id: author,
                username: "Troll",
                preferred_username: "troll",
                domain: "trasee.skillfy.ro",
            } as never,
        },
    };
}

function sampleFeedItem(id: string, author: string, name: string): FeedItem {
    return {
        id: `feed-${id}`,
        actor: "actor-me",
        item: id,
        type: "trail",
        created: new Date().toISOString(),
        expand: {
            item: {
                id,
                name,
                author,
                description: "Descriere traseu",
                distance: 5000,
                duration: 3600,
                elevation_gain: 300,
                elevation_loss: 300,
                photos: [],
                expand: {
                    author: {
                        id: author,
                        username: "Troll",
                        preferred_username: "troll",
                        domain: "trasee.skillfy.ro",
                    },
                },
            } as never,
        },
    };
}

describe("Web moderation UI (CommentCard & FeedCard)", () => {
    it("renders moderation action button on another user's CommentCard and hides card when author is blocked", () => {
        const comment = sampleComment("c-1", "actor-troll", "Comentariu test");
        const visible = render(CommentCard, { props: { comment } });
        expect(visible.body).toContain("Comentariu test");
        expect(visible.body).toContain('data-testid="moderation-more-btn"');

        // Optimistically hide when author is blocked.
        blockedActorIds.set(new Set(["actor-troll"]));
        const hiddenByBlock = render(CommentCard, { props: { comment } });
        expect(hiddenByBlock.body).not.toContain("Comentariu test");

        // Optimistically hide when target is reported.
        resetModerationState();
        hiddenTargets.set(new Set([moderationTargetKey("comment", "c-1")]));
        const hiddenByReport = render(CommentCard, { props: { comment } });
        expect(hiddenByReport.body).not.toContain("Comentariu test");
    });

    it("omits moderation menu on the signed-in user's own CommentCard", () => {
        const own = sampleComment("c-own", "actor-me", "Comentariul meu");
        const rendered = render(CommentCard, { props: { comment: own, mode: "edit" } });
        expect(rendered.body).toContain("Comentariul meu");
        expect(rendered.body).not.toContain('data-testid="moderation-more-btn"');
    });

    it("renders moderation menu on another user's FeedCard and hides card when author is blocked", () => {
        const feedItem = sampleFeedItem("t-1", "actor-troll", "Traseu Troll");
        const visible = render(FeedCard, { props: { feedItem } });
        expect(visible.body).toContain("Traseu Troll");
        expect(visible.body).toContain('data-testid="moderation-more-btn"');

        blockedActorIds.set(new Set(["actor-troll"]));
        const hidden = render(FeedCard, { props: { feedItem } });
        expect(hidden.body).not.toContain("Traseu Troll");
    });
});
