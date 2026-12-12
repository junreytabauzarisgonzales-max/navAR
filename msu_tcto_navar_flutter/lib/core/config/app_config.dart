class AppConfig {
  const AppConfig._();
  static const apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://msu-tcto-navar-backend.vercel.app/api/v1',
  );
}
