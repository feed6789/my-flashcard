import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flashcard_app/config/supabase_config.dart';
import 'package:flashcard_app/core/database/local_database.dart';
import 'package:flashcard_app/core/providers/theme_provider.dart';
import 'package:flashcard_app/features/flashcard/presentation/pages/flashcard_list_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  try {
    print('🚀 Initializing Local Database...');
    LocalDatabase.initialize();
    print('✅ Local Database initialized successfully!');
  } catch (e) {
    print('⚠️ Local Database warning: $e');
  }

  // 2. QUAN TRỌNG: Chạy ứng dụng trước, không chờ Supabase
  runApp(const ProviderScope(child: MyApp()));

  // 3. Supabase khởi tạo bất đồng bộ, thất bại cũng không ảnh hưởng giao diện
  _initSupabaseInBackground();

  // 3. Migrate localStorage -> IndexedDB (chỉ trên Web, chạy 1 lần)
  if (kIsWeb) {
    try {
      print('🚀 Checking migration localStorage -> IndexedDB...');
      await LocalDatabase().migrateFromSharedPrefsToSembast();
      print('✅ Migration check done!');
    } catch (e) {
      print('⚠️ Migration warning: $e');
    }
  }

  runApp(const ProviderScope(child: MyApp()));
}

Future<void> _initSupabaseInBackground() async {
  try {
    await SupabaseConfig.initialize().timeout(
      const Duration(seconds: 5),
      onTimeout: () {
        print('⚠️ Supabase init timeout, running in offline mode');
        return;
      },
    );
    SupabaseConfig.client.auth.onAuthStateChange.listen(
      (data) {},
      onError: (error, stackTrace) {
        print('⚠️ Auth error (offline): $error');
      },
    );
  } catch (e) {
    print('⚠️ Supabase init failed, offline mode: $e');
  }
}

class MyApp extends ConsumerWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    final themeColor = ref.watch(themeColorProvider);

    return MaterialApp(
      title: 'Flashcard App',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme(themeColor),
      darkTheme: AppTheme.darkTheme(themeColor),
      themeMode: themeMode,
      home: const FlashcardListPage(),
    );
  }
}
