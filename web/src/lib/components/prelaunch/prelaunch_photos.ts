// Temporary photos used on the site until launch (owner request 2026-11-26).
// They come from the design canvas (Unsplash, free to use). To replace them later,
// drop new files into static/images/prelaunch/ or change the paths below.
export type PrelaunchPhoto = { src: string; alt: string; position?: string };

export const PRELAUNCH_PHOTOS = {
    hero: { src: "/images/prelaunch/varf-apus.jpg", alt: "Vârf de munte la apus, cu nori", position: "center 40%" },
    clouds: { src: "/images/prelaunch/mare-de-nori.jpg", alt: "Creastă deasupra unei mări de nori" },
    ridge: { src: "/images/prelaunch/creasta.jpg", alt: "Creastă stâncoasă" },
    rocks: { src: "/images/prelaunch/stanci.jpg", alt: "Vârfuri stâncoase în soare" },
    tower: { src: "/images/prelaunch/turn-de-piatra.jpg", alt: "Turn de piatră" },
} satisfies Record<string, PrelaunchPhoto>;
