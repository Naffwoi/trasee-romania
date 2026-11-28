import { normalizeTagName } from "#lib/util/tag_name.ts";

export class Tag {
    id?: string;
    name: string;

    constructor(name: string) {
        this.name = normalizeTagName(name);
    }
}
