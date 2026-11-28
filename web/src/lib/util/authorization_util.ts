import { browser } from "$app/env";
import { PUBLIC_PRIVATE_INSTANCE } from "$app/env/public";

const privateRoutes = [
  "/consent",
  "/settings",
  "/trail/edit/new",
  "/lists/edit/new",
]

const publicRoutes = [
  "/",
  "/login",
  "/api/v1/auth",
  "/api/v1/user",
  "/api/v1/category",
  "/api/v1/health",
  "/api/v1/auth/oauth",
  "/api/v1/live",
  "/register",
  "/privacy",
  "/terms",
  "/api/v1/legal",
  "/auth",
  "/install",
  "/comunitate",
  "/aplicatia",
  "/siguranta",
  "/api/v1/community/reels",
  "/.well-known"
]

export function isRouteProtected(url: URL | undefined) {

  if (url === undefined) {
    return false;
  }

  if (browser && url.hostname !== window.location.hostname) {
    return false;
  }

  const path = url.pathname

  if (PUBLIC_PRIVATE_INSTANCE == "true") {
    return !publicRoutes.some(allowedPath =>
      path === allowedPath || path.startsWith(allowedPath + '/')
    );
  }

  return privateRoutes.some(allowedPath =>
    path === allowedPath || path.startsWith(allowedPath + '/')
  );
}