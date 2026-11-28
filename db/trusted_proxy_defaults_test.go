package main

import (
	"slices"
	"testing"
)

func TestEnsureTrustedProxyDefaultsUsesXRealIP(t *testing.T) {
	app := newRealSchemaApp(t)

	app.Settings().TrustedProxy.Headers = nil
	ensureTrustedProxyDefaults(app)
	if got := app.Settings().TrustedProxy.Headers; !slices.Equal(got, []string{"X-Real-IP"}) {
		t.Fatalf("empty settings -> headers = %v, want [X-Real-IP]", got)
	}

	// Our previous default is upgraded.
	app.Settings().TrustedProxy.Headers = []string{"X-Forwarded-For"}
	ensureTrustedProxyDefaults(app)
	if got := app.Settings().TrustedProxy.Headers; !slices.Equal(got, []string{"X-Real-IP"}) {
		t.Fatalf("legacy default -> headers = %v, want [X-Real-IP]", got)
	}

	// An operator's custom choice is preserved.
	app.Settings().TrustedProxy.Headers = []string{"CF-Connecting-IP"}
	ensureTrustedProxyDefaults(app)
	if got := app.Settings().TrustedProxy.Headers; !slices.Equal(got, []string{"CF-Connecting-IP"}) {
		t.Fatalf("custom headers were overwritten: %v", got)
	}
}
