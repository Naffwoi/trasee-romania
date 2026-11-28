export function openapiOptions(version) {
	return {
		info: {
			title: 'hiiko API',
			version,
			description: 'API documentation for hiiko backend',
		},
		outputPath: 'static/docs/api/hiiko.openapi.json',
		include: ['src/routes/api/v1/**/*.{js,ts}'],
		baseSchemasPath: 'src/lib/models/api/openapi_schemas.ts',
	};
}
