import adapter from '@sveltejs/adapter-node';
import { enhancedImages } from '@sveltejs/enhanced-img';
import { sveltekit } from '@sveltejs/kit/vite';
import { vitePreprocess } from '@sveltejs/vite-plugin-svelte';
import tailwindcss from '@tailwindcss/vite';
import basicSsl from '@vitejs/plugin-basic-ssl';
import fs from 'fs';
import openapiPlugin from 'sveltekit-openapi-generator';
import type { Plugin } from 'vite';
import { defineConfig } from 'vitest/config';
import { openapiOptions } from './openapi.config.js';

const packageJson = JSON.parse(fs.readFileSync('./package.json', 'utf-8'));
const useDevHttps = process.env.VITE_DEV_HTTPS === 'true';
const MAP_ASSET_CACHE_CONTROL = 'public, max-age=86400, stale-while-revalidate=604800';

function isMapStaticAssetPath(urlPath: string | undefined): boolean {
	if (!urlPath) return false;
	const pathname = urlPath.split('?', 1)[0];
	return pathname.startsWith('/styles/') || pathname.startsWith('/sprites/') || pathname.startsWith('/fonts/');
}

function mapAssetDevCachePlugin(): Plugin {
	return {
		name: 'hiiko-map-asset-dev-cache',
		configureServer(server) {
			server.middlewares.use((req, res, next) => {
				if ((req.method === 'GET' || req.method === 'HEAD') && isMapStaticAssetPath(req.url)) {
					res.setHeader('Cache-Control', MAP_ASSET_CACHE_CONTROL);
				}
				next();
			});
		},
	};
}

function maplibreClientChunkPlugin(): Plugin {
	return {
		name: 'hiiko-maplibre-client-chunk',
		configEnvironment(name, envConfig) {
			if (name !== 'client') return;
			type Group = { name: string; test: string | RegExp };
			const output = (envConfig.build as { rolldownOptions?: { output?: { codeSplitting?: { groups?: Group[] } } } } | undefined)
				?.rolldownOptions?.output;
			const existingGroups: Group[] = Array.isArray(output?.codeSplitting?.groups)
				? output.codeSplitting.groups
				: [{ name: 'sveltekit-manifest', test: '<sveltekit:generated>/app-manifest.js' }];
			return {
				build: {
					rolldownOptions: {
						output: {
							codeSplitting: {
								groups: [
									...existingGroups,
									{ name: 'maplibre-gl', test: /node_modules[\\/]maplibre-gl/ },
								],
							},
						},
					},
				},
			};
		},
	};
}

export default defineConfig({
	plugins: [
		...(useDevHttps ? [basicSsl()] : []),
		mapAssetDevCachePlugin(),
		maplibreClientChunkPlugin(),
		enhancedImages(),
		openapiPlugin(openapiOptions(packageJson.version)),
		tailwindcss(),
		sveltekit({
			preprocess: vitePreprocess(),
			csrf: {
				trustedOrigins: ['*']
			},
			adapter: adapter(),
			version: {
				name: packageJson.version
			}
		})
	],
	// Vite only exposes VITE_* to the client; inline the public Mapillary client token at build time (never committed).
	define: {
		'import.meta.env.PUBLIC_MAPILLARY_TOKEN': JSON.stringify(process.env.PUBLIC_MAPILLARY_TOKEN ?? '')
	},
	test: { include: ['src/**/*.{test,spec}.{js,ts}'] },
	ssr: { noExternal: ['three'] },
	...(useDevHttps ? {
		server: {
			https: {},
			host: true
		}
	} : {}),
	...(process.env.HIIKO_ENV == "dev" ? {
		server: {
			// https: {
			// 	key: fs.readFileSync('.svelte-kit/key.pem'),
			// 	cert: fs.readFileSync('.svelte-kit/cert.pem')
			// },
			// host: true, // true
			// port: 443 // 443
		}
	} : {})
});
