import { bindings, defineConfig } from "cf/config";

export default defineConfig({
	worker: {
		name: "spacewall-app",
		compatibilityDate: "2026-11-01",
		compatibilityFlags: [
			"nodejs_compat",
		],
		entrypoint: "src/index.ts",
		observability: {
			enabled: true,
			logs: {
				enabled: true,
				headSamplingRate: 1,
			},
			traces: {
				enabled: true,
				headSamplingRate: 0.05,
			},
		},
		assets: {
			runWorkerFirst: true,
		},
		domains: [
			"spacewall.app",
			"www.spacewall.app",
			"space.yuvraj.tech",
		],
		env: {
			APP_VERSION: bindings.text("1.3.0"),
			MACOS_APP_VERSION: bindings.text("1.3.0"),
			CANONICAL_ORIGIN: bindings.text("https://spacewall.app"),
			CEISIUM_PROJECT_ID: bindings.text("prj_62f41d9a1c3147a5"),
			RELEASES: bindings.r2({
				name: "spacewall-releases",
			}),
			ASSETS: bindings.assets(),
		},
	},
});
