<script lang="ts">
	import { _ } from "svelte-i18n";
</script>

<aside class="space-y-5">
	<!-- Note: "Cele mai urcate săptămâna asta" is omitted because the backend has no 7-day tour ranking endpoint. -->
	<div class="bg-ink text-white rounded-3xl p-7 space-y-3">
		<h2 class="text-[22px] font-extrabold tracking-[-0.015em] leading-snug text-white">
			{$_("site-community-post-heading")}
		</h2>
		<p class="text-[14.5px] text-white/75 leading-relaxed">
			{$_("site-community-post-body")}
		</p>
		<div class="pt-2">
			<a
				href="/aplicatia"
				class="inline-flex items-center justify-center h-11 px-6 rounded-full bg-white hover:bg-mint text-ink font-bold text-[14px] transition-colors"
			>
				{$_("site-nav-get-app")}
			</a>
		</div>
	</div>
</aside>
