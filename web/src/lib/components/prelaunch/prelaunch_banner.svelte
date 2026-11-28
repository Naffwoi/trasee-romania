<script lang="ts">
    import type { PrelaunchPhoto } from "./prelaunch_photos";

    let { photo, height = "h-48 sm:h-64" }: { photo: PrelaunchPhoto; height?: string } = $props();
</script>

<div class="relative overflow-hidden rounded-3xl {height}">
    <img
        src={photo.src}
        alt={photo.alt}
        class="absolute inset-0 w-full h-full object-cover"
        style:object-position={photo.position ?? "center"}
        loading="lazy"
        decoding="async"
    />
</div>
