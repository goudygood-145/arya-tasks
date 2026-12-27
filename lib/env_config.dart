class EnvConfig {
  /// نوع نسخه: 'internal' (داخلی شرکت) یا 'commercial' (تجاری عمومی)
  static const String appEdition = String.fromEnvironment(
    'APP_EDITION',
    defaultValue: 'internal',
  );

  /// آدرس سرور Supabase (برای نسخه داخلی آدرس سرور شرکت، برای تجاری آدرس سرور ابری)
  static const String supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://kvkgyrifhqiukgjkojyx.supabase.co',
  );

  /// کلید عمومی (Anon Key) سرور مربوطه
  static const String supabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: '',
  );

  /// سقف حجم ذخیره‌سازی (بر حسب مگابایت - پیش‌فرض ۱۰۰۰ مگابایت = ۱ گیگابایت)
  static const int storageQuotaMb = int.fromEnvironment(
    'STORAGE_QUOTA_MB',
    defaultValue: 1000,
  );

  static bool get isInternal => appEdition == 'internal';
  static bool get isCommercial => appEdition == 'commercial';

  static String get versionJsonUrl =>
      '$supabaseUrl/storage/v1/object/public/app-releases/version.json';
}
