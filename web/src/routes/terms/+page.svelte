<script lang="ts">
    import LegalDocumentPage from "#lib/components/legal/legal_document_page.svelte";
    import { _ } from "svelte-i18n";

    let { data } = $props();
</script>

<LegalDocumentPage
    legal={data.legal}
    fallbackTitle={$_("terms-and-conditions")}
    otherHref="/privacy"
    otherLabel={$_("privacy-policy")}
/>
