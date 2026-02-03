import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_animate/flutter_animate.dart';

// --- IMPORT PRINT ---
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

// --- CONFIG IP ---
const String baseUrl = kIsWeb 
    ? "http://localhost/sia_api/api.php" 
    : "http://10.0.2.2/sia_api/api.php";

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    MultiProvider(
      providers: [ChangeNotifierProvider(create: (_) => SiaProvider())],
      child: const MyApp(),
    ),
  );
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<SiaProvider>(context);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'SIA Pro Mobile',
      theme: ThemeData(
        brightness: Brightness.light,
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF4F46E5)),
        textTheme: GoogleFonts.dmSansTextTheme(),
        scaffoldBackgroundColor: const Color(0xFFF3F4F6),
      ),
      darkTheme: ThemeData(
        brightness: Brightness.dark,
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF6366F1), brightness: Brightness.dark),
        textTheme: GoogleFonts.dmSansTextTheme(ThemeData.dark().textTheme),
        scaffoldBackgroundColor: const Color(0xFF111827),
      ),
      themeMode: provider.isDarkMode ? ThemeMode.dark : ThemeMode.light,
      home: provider.currentUser == null ? const LoginPage() : const MainLayout(),
    );
  }
}

// --- PROVIDER (LOGIC TETAP) ---
class SiaProvider extends ChangeNotifier {
  Map<String, dynamic>? _currentUser;
  Map<String, dynamic>? get currentUser => _currentUser;
  bool _isDarkMode = false;
  bool get isDarkMode => _isDarkMode;

  List<dynamic> barangList = [];
  List<dynamic> pelangganList = [];
  List<dynamic> jurnalList = [];
  List<dynamic> riwayatList = [];
  
  String omsetTotal = "0";
  String transTotal = "0";
  String omsetToday = "0";
  String transToday = "0";
  List<FlSpot> chartData = [];

  List<Map<String, dynamic>> keranjang = [];
  bool isLoading = false;

  void toggleTheme(bool value) { _isDarkMode = value; notifyListeners(); }
  
  String formatRupiah(dynamic number) {
    return NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0).format(number);
  }

  Future<bool> login(String username, String password) async {
    isLoading = true; notifyListeners();
    try {
      final res = await http.post(Uri.parse('$baseUrl?action=login'), body: {'username': username, 'password': password});
      final data = jsonDecode(res.body);
      if (data['status'] == 'success') {
        _currentUser = data['data'];
        isLoading = false; notifyListeners(); return true;
      }
    } catch (e) { print(e); }
    isLoading = false; notifyListeners(); return false;
  }

  void logout() { _currentUser = null; barangList.clear(); keranjang.clear(); notifyListeners(); }

  Future<void> fetchData(String endpoint) async {
    isLoading = true;
    try {
      final res = await http.get(Uri.parse('$baseUrl?action=$endpoint'));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (endpoint == 'get_barang') barangList = data;
        if (endpoint == 'get_pelanggan') pelangganList = data;
        if (endpoint == 'get_jurnal') jurnalList = data;
        if (endpoint == 'get_riwayat') riwayatList = data;
        if (endpoint == 'get_dashboard') {
          omsetTotal = data['omset_all'].toString();
          transTotal = data['transaksi_all'].toString();
          omsetToday = data['omset_today'].toString();
          transToday = data['transaksi_today'].toString();
          List<dynamic> chartRaw = data['chart'];
          chartData.clear();
          for (int i = 0; i < chartRaw.length; i++) {
            chartData.add(FlSpot(i.toDouble(), double.parse(chartRaw[i]['total'])));
          }
        }
      }
    } catch (e) { print(e); }
    isLoading = false; notifyListeners();
  }

  Future<bool> crudPost(String action, Map<String, String> body) async {
    isLoading = true; notifyListeners();
    try {
      final res = await http.post(Uri.parse('$baseUrl?action=$action'), body: body);
      isLoading = false; notifyListeners();
      if (res.statusCode == 200) {
        if (action.contains('barang')) fetchData('get_barang');
        if (action.contains('pelanggan')) fetchData('get_pelanggan');
        return true;
      }
    } catch (e) { 
      print(e); 
      isLoading = false; notifyListeners();
    }
    return false;
  }

  void tambahKeKeranjang(dynamic barang) {
    int index = keranjang.indexWhere((element) => element['id'] == barang['id']);
    if (index != -1) {
      keranjang[index]['qty']++;
      keranjang[index]['subtotal'] = double.parse(barang['harga']) * keranjang[index]['qty'];
    } else {
      keranjang.add({
        'id': barang['id'],
        'nama': barang['nama_barang'],
        'harga': double.parse(barang['harga']),
        'qty': 1,
        'subtotal': double.parse(barang['harga']),
      });
    }
    notifyListeners();
  }
  
  void resetKeranjang() { keranjang.clear(); notifyListeners(); }
  double get totalBelanja => keranjang.fold(0, (sum, item) => sum + item['subtotal']);

  Future<bool> checkout(int pelangganId) async {
    if (keranjang.isEmpty) return false;
    final body = jsonEncode({'pelanggan_id': pelangganId, 'total': totalBelanja, 'items': keranjang});
    try {
      final res = await http.post(Uri.parse('$baseUrl?action=checkout'), body: body);
      if (res.statusCode == 200) {
        fetchData('get_barang'); fetchData('get_dashboard'); fetchData('get_riwayat'); fetchData('get_jurnal');
        return true;
      }
    } catch (e) { print(e); }
    return false;
  }
}

// --- LOGIN PAGE ---
class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _userC = TextEditingController();
  final _passC = TextEditingController();
  bool _obscure = true;

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<SiaProvider>(context);
    return Scaffold(
      body: Stack(
        children: [
          Container(decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0xFF4338CA), Color(0xFF6366F1), Color(0xFF818CF8)], begin: Alignment.topLeft, end: Alignment.bottomRight))),
          Positioned(top: -50, right: -50, child: Container(width: 200, height: 200, decoration: BoxDecoration(color: Colors.white.withOpacity(0.1), shape: BoxShape.circle)).animate(onPlay: (c) => c.repeat(reverse: true)).scale(duration: 2.seconds)),
          Positioned(bottom: -50, left: -30, child: Container(width: 150, height: 150, decoration: BoxDecoration(color: Colors.white.withOpacity(0.1), shape: BoxShape.circle)).animate(onPlay: (c) => c.repeat(reverse: true)).scale(duration: 3.seconds)),
          Positioned(top: 100, left: 50, child: Icon(FontAwesomeIcons.chartLine, size: 60, color: Colors.white.withOpacity(0.15)).animate(onPlay: (c) => c.repeat(reverse: true)).moveY(begin: 0, end: -20, duration: 2.seconds)),
          Center(
            child: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    Container(padding: const EdgeInsets.all(20), decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.2), blurRadius: 20)]), child: const Icon(FontAwesomeIcons.store, size: 45, color: Color(0xFF4F46E5))).animate().scale(curve: Curves.elasticOut),
                    const SizedBox(height: 20),
                    Text("Sistem Informasi Akuntansi", style: GoogleFonts.dmSans(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.white)).animate().fadeIn().slideY(),
                    const SizedBox(height: 30),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 380),
                      child: Card(
                        elevation: 10, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                        color: Colors.white.withOpacity(0.95),
                        child: Padding(
                          padding: const EdgeInsets.all(30),
                          child: Column(children: [
                            TextField(controller: _userC, decoration: InputDecoration(labelText: "Username", prefixIcon: const Icon(Icons.person_outline), border: OutlineInputBorder(borderRadius: BorderRadius.circular(15)))),
                            const SizedBox(height: 20),
                            TextField(controller: _passC, obscureText: _obscure, decoration: InputDecoration(labelText: "Password", prefixIcon: const Icon(Icons.lock_outline), suffixIcon: IconButton(icon: Icon(_obscure?Icons.visibility_off:Icons.visibility), onPressed: ()=>setState(()=>_obscure=!_obscure)), border: OutlineInputBorder(borderRadius: BorderRadius.circular(15)))),
                            const SizedBox(height: 30),
                            SizedBox(width: double.infinity, height: 55, child: ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF4F46E5), foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15))), onPressed: provider.isLoading ? null : () async {
                              if (_userC.text.isEmpty || _passC.text.isEmpty) return;
                              if (!await provider.login(_userC.text, _passC.text) && context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Login Gagal!"), backgroundColor: Colors.red));
                            }, child: provider.isLoading ? const CircularProgressIndicator(color: Colors.white) : const Text("MASUK APLIKASI", style: TextStyle(fontWeight: FontWeight.bold))))
                          ]),
                        ),
                      ).animate().slideY(begin: 0.1),
                    ),
                    const SizedBox(height: 30),
                    Text("© 2026 Toko Maju Jaya Tech", style: TextStyle(color: Colors.white.withOpacity(0.6), fontSize: 12)),
                  ],
                ),
              ),
            ),
          )
        ],
      ),
    );
  }
}

// --- MAIN LAYOUT ---
class MainLayout extends StatefulWidget {
  const MainLayout({super.key});
  @override
  State<MainLayout> createState() => _MainLayoutState();
}

class _MainLayoutState extends State<MainLayout> {
  int _selectedIndex = 0;
  
  final List<Widget> _pages = const [
    DashboardPage(), 
    PosPage(), 
    BarangPage(), 
    PelangganPage(), 
    RiwayatPage(), 
    JurnalPage(), 
    SettingsPage(),
  ];

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<SiaProvider>(context);
    final isDark = provider.isDarkMode;
    final isMobile = MediaQuery.of(context).size.width < 900;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if(provider.barangList.isEmpty) {
         provider.fetchData('get_dashboard'); provider.fetchData('get_barang'); provider.fetchData('get_pelanggan'); provider.fetchData('get_riwayat'); provider.fetchData('get_jurnal');
      }
    });

    return Scaffold(
      appBar: isMobile ? AppBar(
        title: Text(["Dashboard","Kasir","Data Barang","Data Pelanggan","Riwayat","Jurnal","Pengaturan"][_selectedIndex], style: const TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: isDark ? const Color(0xFF1F2937) : const Color(0xFF4F46E5),
        foregroundColor: Colors.white,
        elevation: 0,
      ) : null,
      drawer: isMobile ? Drawer(child: _sidebarContent(provider, isDark)) : null,
      body: Row(
        children: [
          if (!isMobile) SizedBox(width: 260, child: _sidebarContent(provider, isDark)),
          Expanded(child: Stack(
            children: [
              Container(decoration: BoxDecoration(gradient: LinearGradient(colors: isDark ? [const Color(0xFF111827), const Color(0xFF1F2937)] : [const Color(0xFFF3F4F6), const Color(0xFFE0E7FF)], begin: Alignment.topCenter, end: Alignment.bottomCenter))),
              Column(children: [
                if (!isMobile) Container(
                  padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 25),
                  child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(["Dashboard","Kasir","Data Barang","Data Pelanggan","Riwayat","Jurnal","Pengaturan"][_selectedIndex], style: GoogleFonts.dmSans(fontSize: 26, fontWeight: FontWeight.bold)),
                      Text("Sistem Informasi Akuntansi Terintegrasi", style: TextStyle(color: Colors.grey.shade500, fontSize: 14)),
                    ]),
                    IconButton(onPressed: () {}, icon: const Icon(Icons.notifications_active_outlined, size: 28))
                  ]),
                ),
                Expanded(child: Padding(padding: EdgeInsets.all(isMobile ? 10 : 20), child: AnimatedSwitcher(duration: const Duration(milliseconds: 400), child: _pages[_selectedIndex])))
              ])
            ],
          ))
        ],
      ),
    );
  }

  Widget _sidebarContent(SiaProvider provider, bool isDark) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: isDark ? [const Color(0xFF1F2937), const Color(0xFF111827)] : [const Color(0xFF4F46E5), const Color(0xFF4338CA)], begin: Alignment.topLeft, end: Alignment.bottomRight),
      ),
      child: Column(children: [
        const SizedBox(height: 50),
        CircleAvatar(radius: 35, backgroundColor: Colors.white24, child: const Icon(Icons.person, color: Colors.white, size: 35)).animate().scale(delay: 200.ms),
        const SizedBox(height: 10),
        Text(provider.currentUser!['nama'], style: GoogleFonts.dmSans(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18)).animate().fadeIn(delay: 300.ms),
        Text(provider.currentUser!['role'].toUpperCase(), style: const TextStyle(color: Colors.white70, fontSize: 12, letterSpacing: 1.5)),
        const SizedBox(height: 30),
        Expanded(child: ListView(padding: const EdgeInsets.symmetric(horizontal: 15), children: [
          _menuItem(0, "Dashboard", FontAwesomeIcons.chartPie),
          _menuItem(1, "Kasir (POS)", FontAwesomeIcons.cartShopping),
          _menuItem(2, "Data Barang", FontAwesomeIcons.boxesStacked),
          _menuItem(3, "Data Pelanggan", FontAwesomeIcons.users),
          const Divider(color: Colors.white24, height: 30),
          _menuItem(4, "Riwayat Transaksi", FontAwesomeIcons.clockRotateLeft),
          _menuItem(5, "Jurnal Akuntansi", FontAwesomeIcons.fileInvoiceDollar),
          _menuItem(6, "Pengaturan", FontAwesomeIcons.gear),
        ]))
      ]),
    );
  }

  Widget _menuItem(int index, String title, IconData icon) {
    bool active = _selectedIndex == index;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        onTap: () {
          setState(() => _selectedIndex = index);
          if (MediaQuery.of(context).size.width < 900) Navigator.pop(context);
        }, 
        selected: active,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
        tileColor: active ? Colors.white.withOpacity(0.2) : null,
        leading: FaIcon(icon, color: Colors.white, size: 20),
        title: Text(title, style: TextStyle(color: active ? Colors.white : Colors.white70, fontWeight: FontWeight.w600)),
      ),
    );
  }
}

// --- 1. DASHBOARD ---
class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key});
  @override
  Widget build(BuildContext context) {
    final p = Provider.of<SiaProvider>(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isMobile = MediaQuery.of(context).size.width < 600;

    return RefreshIndicator(
      onRefresh: () async => p.fetchData('get_dashboard'),
      child: ListView(children: [
        GridView.count(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: isMobile ? 2 : 4,
          crossAxisSpacing: 15,
          mainAxisSpacing: 15,
          childAspectRatio: isMobile ? 1.3 : 1.5,
          children: [
            _card("Total Omset", p.formatRupiah(double.parse(p.omsetTotal)), const Color(0xFF6366F1), FontAwesomeIcons.wallet, isDark),
            _card("Transaksi", "${p.transTotal} Order", const Color(0xFFEC4899), FontAwesomeIcons.bagShopping, isDark),
            _card("Omset Hari Ini", p.formatRupiah(double.parse(p.omsetToday)), const Color(0xFF10B981), FontAwesomeIcons.chartLine, isDark),
            _card("Order Hari Ini", "${p.transToday} Order", const Color(0xFFF59E0B), FontAwesomeIcons.users, isDark),
          ],
        ).animate().slideY(begin: 0.2, duration: 600.ms),
        const SizedBox(height: 30),
        Container(
          padding: const EdgeInsets.all(25),
          decoration: BoxDecoration(color: isDark ? const Color(0xFF1F2937) : Colors.white, borderRadius: BorderRadius.circular(20), boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 20)]),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text("Analitik 7 Hari Terakhir", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 20),
            SizedBox(height: 300, child: LineChart(LineChartData(
              gridData: FlGridData(show: false),
              titlesData: const FlTitlesData(topTitles: AxisTitles(), rightTitles: AxisTitles()), borderData: FlBorderData(show: false),
              lineBarsData: [LineChartBarData(spots: p.chartData.isEmpty?[const FlSpot(0,0)]:p.chartData, isCurved: true, gradient: const LinearGradient(colors: [Colors.blue, Colors.purple]), barWidth: 4, isStrokeCapRound: true, dotData: const FlDotData(show: true), belowBarData: BarAreaData(show: true, gradient: LinearGradient(colors: [Colors.blue.withOpacity(0.3), Colors.transparent], begin: Alignment.topCenter, end: Alignment.bottomCenter)))]
            )))
          ]),
        ).animate().fadeIn(delay: 400.ms).slideY(begin: 0.1)
      ]),
    );
  }
  Widget _card(String t, String v, Color c, IconData i, bool d) {
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(color: d?const Color(0xFF1F2937):Colors.white, borderRadius: BorderRadius.circular(20), boxShadow: [BoxShadow(color: c.withOpacity(0.1), blurRadius: 10, offset: const Offset(0,5))]),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        CircleAvatar(backgroundColor: c.withOpacity(0.1), child: FaIcon(i, color: c, size: 20)),
        const SizedBox(height: 10),
        Text(v, style: GoogleFonts.dmSans(fontSize: 16, fontWeight: FontWeight.bold), maxLines: 1, overflow: TextOverflow.ellipsis),
        Text(t, style: TextStyle(color: Colors.grey.shade500, fontSize: 11), textAlign: TextAlign.center)
      ]),
    );
  }
}

// --- 2. POS PAGE ---
class PosPage extends StatefulWidget { const PosPage({super.key}); @override State<PosPage> createState() => _PosPageState(); }
class _PosPageState extends State<PosPage> {
  dynamic selectedPelanggan;
  @override
  Widget build(BuildContext context) {
    final p = Provider.of<SiaProvider>(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isMobile = MediaQuery.of(context).size.width < 900;

    Widget itemList = Column(children: [
      TextField(decoration: InputDecoration(hintText: "Cari produk...", prefixIcon: const Icon(Icons.search), filled: true, fillColor: isDark?const Color(0xFF374151):Colors.white, border: OutlineInputBorder(borderRadius: BorderRadius.circular(15), borderSide: BorderSide.none))),
      const SizedBox(height: 20),
      Expanded(child: GridView.builder(
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 180, childAspectRatio: 0.75, crossAxisSpacing: 10, mainAxisSpacing: 10),
        itemCount: p.barangList.length,
        itemBuilder: (ctx, i) {
          final item = p.barangList[i];
          return GestureDetector(
            onTap: () => p.tambahKeKeranjang(item),
            child: Container(
              decoration: BoxDecoration(color: isDark?const Color(0xFF1F2937):Colors.white, borderRadius: BorderRadius.circular(15), boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 5)]),
              child: Column(children: [
                Expanded(child: Container(decoration: BoxDecoration(color: isDark?Colors.black26:Colors.blue.shade50, borderRadius: const BorderRadius.vertical(top: Radius.circular(15))), child: const Center(child: Icon(FontAwesomeIcons.boxOpen, size: 30, color: Colors.blue)))),
                Padding(padding: const EdgeInsets.all(10), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(item['nama_barang'], style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14), maxLines: 2), const SizedBox(height: 5), Text(p.formatRupiah(double.parse(item['harga'])), style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.green, fontSize: 12))]))
              ]),
            ),
          ).animate().scale(delay: Duration(milliseconds: i * 50));
        },
      ))
    ]);

    Widget cartList = Container(
      decoration: BoxDecoration(color: isDark?const Color(0xFF1F2937):Colors.white, borderRadius: BorderRadius.circular(20), boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 15)]),
      child: Column(children: [
        Padding(padding: const EdgeInsets.all(15), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text("Keranjang", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)), IconButton(icon: const Icon(Icons.delete_outline, color: Colors.red), onPressed: ()=>p.resetKeranjang())])),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 15), child: Container(padding: const EdgeInsets.symmetric(horizontal: 10), decoration: BoxDecoration(border: Border.all(color: Colors.grey.shade300), borderRadius: BorderRadius.circular(10)), child: DropdownButtonHideUnderline(child: DropdownButton<dynamic>(isExpanded: true, hint: const Text("Pilih Pelanggan"), value: selectedPelanggan, items: p.pelangganList.map((c)=>DropdownMenuItem(value: c, child: Text(c['nama_pelanggan']))).toList(), onChanged: (v)=>setState(()=>selectedPelanggan=v))))),
        const Divider(),
        // --- PERBAIKAN DI SINI (Error 1) ---
        Expanded(child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 15), 
            itemCount: p.keranjang.length, 
            separatorBuilder: (ctx, i) => const Divider(), // <-- FIX: (,_)=> diganti (ctx, i)=>
            itemBuilder: (ctx, i) {
              final item = p.keranjang[i];
              return ListTile(contentPadding: EdgeInsets.zero, title: Text(item['nama'], style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)), subtitle: Text("${item['qty']} x ${p.formatRupiah(item['harga'])}"), trailing: Text(p.formatRupiah(item['subtotal']), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)));
        })),
        Container(padding: const EdgeInsets.all(15), decoration: BoxDecoration(color: isDark?Colors.black12:Colors.grey.shade50, borderRadius: const BorderRadius.vertical(bottom: Radius.circular(20))), child: Column(children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text("Total", style: TextStyle(fontSize: 16)), Text(p.formatRupiah(p.totalBelanja), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.blue))]),
          const SizedBox(height: 10),
          SizedBox(width: double.infinity, height: 45, child: ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF4F46E5), foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))), onPressed: () async {
            if (p.keranjang.isEmpty) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Keranjang Kosong!"))); return; }
            if (selectedPelanggan == null) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Pilih Pelanggan!"), backgroundColor: Colors.orange)); return; }
            final items = List<Map<String,dynamic>>.from(p.keranjang); final total = p.totalBelanja; final cName = selectedPelanggan['nama_pelanggan'];
            bool s = await p.checkout(int.parse(selectedPelanggan['id']));
            if(s && context.mounted) {
              p.resetKeranjang(); setState(()=>selectedPelanggan=null);
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(behavior: SnackBarBehavior.floating, backgroundColor: Colors.green.shade600, margin: const EdgeInsets.all(20), content: const Row(children: [Icon(Icons.check_circle, color: Colors.white), SizedBox(width: 10), Text("Transaksi Berhasil!", style: TextStyle(fontWeight: FontWeight.bold))])));
              showDialog(context: context, builder: (_) => StrukDialog(items: items, total: total, customer: cName, date: DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now())));
            }
          }, child: const Text("BAYAR", style: TextStyle(fontWeight: FontWeight.bold))))
        ]))
      ]),
    );

    return isMobile 
      ? Column(children: [Expanded(flex: 3, child: itemList), const SizedBox(height: 10), Expanded(flex: 2, child: cartList)])
      : Row(children: [Expanded(flex: 7, child: itemList), const SizedBox(width: 20), Expanded(flex: 3, child: cartList)]);
  }
}

// --- WIDGET STRUK (PRINT ENABLED) ---
class StrukDialog extends StatefulWidget {
  final List items;
  final double total;
  final String customer;
  final String date;
  
  const StrukDialog({
    super.key, 
    required this.items, 
    required this.total, 
    required this.customer, 
    required this.date
  });

  @override 
  State<StrukDialog> createState() => _StrukDialogState();
}

class _StrukDialogState extends State<StrukDialog> {
  bool isPrinting = false;

  Future<void> _printStruk() async {
    setState(() => isPrinting = true);
    try {
      final doc = pw.Document();
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.roll80, 
          build: (pw.Context context) {
            return pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Center(child: pw.Text("TOKO MAJU JAYA TECH", style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 14))),
                pw.Center(child: pw.Text("Jl. Teknologi No. 1, Jakarta")),
                pw.Divider(),
                pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [pw.Text("Tgl: ${widget.date}", style: const pw.TextStyle(fontSize: 10)), pw.Text("Plg: ${widget.customer}", style: const pw.TextStyle(fontSize: 10))]),
                pw.Divider(),
                ...widget.items.map((item) {
                  return pw.Padding(padding: const pw.EdgeInsets.only(bottom: 2), child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
                        pw.Expanded(child: pw.Text("${item['nama'] ?? item['nama_barang']} x${item['qty']}", style: const pw.TextStyle(fontSize: 10))),
                        pw.Text(NumberFormat.currency(locale:'id_ID',symbol:'',decimalDigits:0).format(double.parse(item['subtotal'].toString())), style: const pw.TextStyle(fontSize: 10)),
                  ]));
                }).toList(),
                pw.Divider(),
                pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [pw.Text("TOTAL", style: pw.TextStyle(fontWeight: pw.FontWeight.bold)), pw.Text(NumberFormat.currency(locale:'id_ID',symbol:'Rp ',decimalDigits:0).format(widget.total), style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 14))]),
                pw.SizedBox(height: 20),
                pw.Center(child: pw.Text("Terima Kasih", style: const pw.TextStyle(fontSize: 10))),
              ],
            );
          },
        ),
      );
      await Printing.layoutPdf(onLayout: (PdfPageFormat format) async => doc.save(), name: 'Struk-${widget.customer}-${widget.date}');
    } catch (e) {
      debugPrint("Error printing: $e");
    } finally {
      if (mounted) setState(() => isPrinting = false);
    }
  }

  @override 
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Container(
        padding: const EdgeInsets.all(25), width: 400,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), color: Colors.white),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.check_circle, color: Colors.green, size: 70).animate().scale(),
          const SizedBox(height: 15),
          Text("PEMBAYARAN SUKSES", style: GoogleFonts.dmSans(fontWeight: FontWeight.bold, fontSize: 22, color: Colors.black87)),
          const Divider(height: 30, thickness: 1.5),
          _row("Tanggal", widget.date), _row("Pelanggan", widget.customer),
          const SizedBox(height: 15),
          Container(height: 150, padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: Colors.grey.shade50, borderRadius: BorderRadius.circular(10)), child: ListView.builder(itemCount: widget.items.length, itemBuilder: (c,i){
                final x = widget.items[i];
                return Padding(padding: const EdgeInsets.only(bottom: 5), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text("${x['nama_barang']??x['nama']} x${x['qty']}", style: const TextStyle(fontSize: 13, color: Colors.black87)), Text(NumberFormat.currency(locale:'id_ID',symbol:'',decimalDigits:0).format(double.parse(x['subtotal'].toString())), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.black87))]));
          })),
          const Divider(height: 30),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text("TOTAL BAYAR", style: TextStyle(fontWeight: FontWeight.bold, color: Colors.black87)), Text(NumberFormat.currency(locale:'id_ID',symbol:'Rp ',decimalDigits:0).format(widget.total), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 20, color: Colors.black87))]),
          const SizedBox(height: 25),
          Row(children: [
            Expanded(child: OutlinedButton.icon(onPressed: isPrinting ? null : _printStruk, icon: isPrinting ? const SizedBox(width:16,height:16,child:CircularProgressIndicator(strokeWidth:2)) : const Icon(Icons.print), label: Text(isPrinting ? "Memproses..." : "Cetak Struk"))), 
            const SizedBox(width: 10), 
            Expanded(child: ElevatedButton(onPressed: ()=>Navigator.pop(context), style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF4F46E5), foregroundColor: Colors.white), child: const Text("Tutup")))
          ])
        ]),
      ),
    ).animate().scale(duration: 300.ms, curve: Curves.easeOutBack);
  }
  Widget _row(String k, String v) => Padding(padding: const EdgeInsets.only(bottom: 5), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(k, style: const TextStyle(color: Colors.grey, fontSize: 13)), Text(v, style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.black87, fontSize: 13))]));
}

// --- 5. RIWAYAT PAGE ---
class RiwayatPage extends StatelessWidget {
  const RiwayatPage({super.key});
  @override
  Widget build(BuildContext context) {
    final p = Provider.of<SiaProvider>(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    
    if(p.riwayatList.isEmpty) return Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(FontAwesomeIcons.fileInvoice, size: 60, color: Colors.grey.shade300), const SizedBox(height: 20), Text("Belum ada transaksi", style: TextStyle(color: Colors.grey.shade500))]));

    return ListView.builder(
      itemCount: p.riwayatList.length,
      itemBuilder: (ctx, i) {
        final t = p.riwayatList[i];
        final items = t['items'] as List;
        return Card(
          elevation: 0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          color: isDark ? const Color(0xFF1F2937) : Colors.white,
          margin: const EdgeInsets.only(bottom: 15),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(children: [
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Row(children: [
                  Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: Colors.blue.withOpacity(0.1), borderRadius: BorderRadius.circular(12)), child: const Icon(Icons.receipt_long, color: Colors.blue)),
                  const SizedBox(width: 15),
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(t['nama_pelanggan'], style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)), Text(t['tanggal'], style: const TextStyle(color: Colors.grey, fontSize: 12))])
                ]),
                Text(p.formatRupiah(double.parse(t['total'])), style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.green, fontSize: 18)),
              ]),
              const Divider(height: 30),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Text("${items.length} Item Dibeli", style: const TextStyle(color: Colors.grey)),
                ElevatedButton.icon(style: ElevatedButton.styleFrom(backgroundColor: isDark?Colors.black26:Colors.grey.shade100, foregroundColor: isDark?Colors.white:Colors.black, elevation: 0), icon: const Icon(Icons.print, size: 16), label: const Text("Lihat Struk"), onPressed: () {
                  showDialog(context: context, builder: (_) => StrukDialog(items: items, total: double.parse(t['total']), customer: t['nama_pelanggan'], date: t['tanggal']));
                })
              ])
            ]),
          ),
        ).animate().slideX(delay: Duration(milliseconds: i * 50)).fadeIn();
      },
    );
  }
}

// --- GENERIC TABLE (SMART RESPONSIVE) ---
class GenericTablePage extends StatelessWidget {
  final String title; final List<String> headers; final List<List<String>> data; final VoidCallback? onAdd; final Function(int id)? onDelete; final Function(dynamic item)? onEdit; final List<dynamic> rawItems;
  const GenericTablePage({super.key, required this.title, required this.headers, required this.data, this.onAdd, this.onDelete, this.onEdit, required this.rawItems});
  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isMobile = MediaQuery.of(context).size.width < 600;

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: onAdd!=null?FloatingActionButton(onPressed: onAdd, backgroundColor: const Color(0xFF4F46E5), child: const Icon(Icons.add, color: Colors.white)).animate().scale():null,
      body: isMobile 
        ? ListView.builder(
            itemCount: data.length,
            itemBuilder: (ctx, i) {
              return Card(
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                color: isDark ? const Color(0xFF1F2937) : Colors.white,
                margin: const EdgeInsets.only(bottom: 15),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      for(int k=0; k<headers.length; k++)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                              Text(headers[k], style: TextStyle(color: Colors.grey.shade500, fontSize: 12)),
                              Text(data[i][k], style: const TextStyle(fontWeight: FontWeight.bold))
                          ]),
                        ),
                      if(onDelete != null) const Divider(),
                      if(onDelete != null)
                      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                          TextButton.icon(icon: const Icon(Icons.edit, color: Colors.blue), label: const Text("Edit"), onPressed: () => onEdit!(rawItems[i])),
                          TextButton.icon(icon: const Icon(Icons.delete, color: Colors.red), label: const Text("Hapus", style: TextStyle(color: Colors.red)), onPressed: () => onDelete!(int.parse(rawItems[i]['id']))),
                      ])
                    ],
                  ),
                ),
              ).animate().slideY(delay: Duration(milliseconds: i * 50));
            },
          )
        : Card(elevation:0, color: isDark?const Color(0xFF1F2937):Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)), child: SizedBox(width: double.infinity, child: SingleChildScrollView(padding: const EdgeInsets.all(20), child: DataTable(
            headingTextStyle: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF4F46E5)),
            columns: [...headers.map((h)=>DataColumn(label: Text(h))), if(onDelete!=null)const DataColumn(label: Text("Aksi"))],
            rows: List.generate(data.length, (i)=>DataRow(cells: [...data[i].map((c)=>DataCell(Text(c))), if(onDelete!=null)DataCell(Row(children: [IconButton(icon: const Icon(Icons.edit,color:Colors.blue), onPressed: ()=>onEdit!(rawItems[i])), IconButton(icon: const Icon(Icons.delete,color:Colors.red), onPressed: ()=>onDelete!(int.parse(rawItems[i]['id']))) ])) ])) 
          )))).animate().fadeIn().slideY(begin: 0.1),
    );
  }
}

// --- CRUD PAGES (BARANG & PELANGGAN) ---
class BarangPage extends StatelessWidget { const BarangPage({super.key}); @override Widget build(BuildContext context) { final p = Provider.of<SiaProvider>(context); return GenericTablePage(title: "Barang", headers: const ["Kode","Nama","Harga","Stok"], rawItems: p.barangList, data: p.barangList.map((e)=>[e['kode_barang'].toString(),e['nama_barang'].toString(),p.formatRupiah(double.parse(e['harga'])),e['stok'].toString()]).toList(), onAdd: ()=>_f(context), onEdit: (i)=>_f(context,i), onDelete: (id)=>p.crudPost('delete_barang', {'id':id.toString()})); } 
void _f(BuildContext context, [dynamic item]) { final p=Provider.of<SiaProvider>(context,listen:false); final c1=TextEditingController(text:item?['kode_barang']); final c2=TextEditingController(text:item?['nama_barang']); final c3=TextEditingController(text:item?['harga']); final c4=TextEditingController(text:item?['stok']); showDialog(context: context, barrierDismissible: false, builder: (ctx)=>AlertDialog(shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(20)), title: Text(item==null?"Tambah Produk":"Edit Produk"), content: Column(mainAxisSize: MainAxisSize.min, children: [TextField(controller:c1,decoration:const InputDecoration(labelText:"Kode")),TextField(controller:c2,decoration:const InputDecoration(labelText:"Nama")),TextField(controller:c3,decoration:const InputDecoration(labelText:"Harga")),TextField(controller:c4,decoration:const InputDecoration(labelText:"Stok"))]), actions: [TextButton(onPressed: ()=>Navigator.pop(ctx),child:const Text("Batal")),ElevatedButton(onPressed: () async { final body = {'kode_barang':c1.text, 'nama_barang':c2.text, 'harga':c3.text, 'stok':c4.text}; if(item!=null) body['id']=item['id']; bool success = await p.crudPost(item==null?'add_barang':'update_barang', body); if(success && ctx.mounted){Navigator.pop(ctx);ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Data Tersimpan"), backgroundColor: Colors.green));}},style:ElevatedButton.styleFrom(backgroundColor:const Color(0xFF4F46E5),foregroundColor:Colors.white),child:const Text("Simpan"))])); }}

class PelangganPage extends StatelessWidget { const PelangganPage({super.key}); @override Widget build(BuildContext context) { final p = Provider.of<SiaProvider>(context); return GenericTablePage(title: "Pelanggan", headers: const ["Nama","Alamat","HP"], rawItems: p.pelangganList, data: p.pelangganList.map((e)=>[e['nama_pelanggan'].toString(),e['alamat'].toString(),e['no_hp'].toString()]).toList(), onAdd: ()=>_f(context), onEdit: (i)=>_f(context,i), onDelete: (id)=>p.crudPost('delete_pelanggan', {'id':id.toString()})); }
void _f(BuildContext context, [dynamic item]) { final p=Provider.of<SiaProvider>(context,listen:false); final c1=TextEditingController(text:item?['nama_pelanggan']); final c2=TextEditingController(text:item?['alamat']); final c3=TextEditingController(text:item?['no_hp']); showDialog(context: context, barrierDismissible: false, builder: (ctx)=>AlertDialog(shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(20)), title: Text(item==null?"Tambah Pelanggan":"Edit Data"), content: Column(mainAxisSize: MainAxisSize.min, children: [TextField(controller:c1,decoration:const InputDecoration(labelText:"Nama")),TextField(controller:c2,decoration:const InputDecoration(labelText:"Alamat")),TextField(controller:c3,decoration:const InputDecoration(labelText:"HP"))]), actions: [TextButton(onPressed: ()=>Navigator.pop(ctx),child:const Text("Batal")),ElevatedButton(onPressed: () async { final body = {'nama_pelanggan':c1.text, 'alamat':c2.text, 'no_hp':c3.text}; if(item!=null) body['id']=item['id']; bool success = await p.crudPost(item==null?'add_pelanggan':'update_pelanggan', body); if(success && ctx.mounted){Navigator.pop(ctx);ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Data Tersimpan"), backgroundColor: Colors.green));}},style:ElevatedButton.styleFrom(backgroundColor:const Color(0xFF4F46E5),foregroundColor:Colors.white),child:const Text("Simpan"))])); }}

// --- PERBAIKAN DI SINI (Error 2) ---
class JurnalPage extends StatelessWidget { 
  const JurnalPage({super.key}); 
  @override Widget build(BuildContext context) { 
    final p = Provider.of<SiaProvider>(context); 
    // HAPUS: rawItems: const [] (karena sudah ada rawItems: p.jurnalList sebelumnya)
    return GenericTablePage(
      title: "Jurnal", 
      headers: const ["Tanggal","Debit","Kredit","Nominal"], 
      rawItems: p.jurnalList, 
      data: p.jurnalList.map((e)=>[e['tanggal'].toString(),e['akun_debit'].toString(),e['akun_kredit'].toString(),p.formatRupiah(double.parse(e['jumlah']))]).toList(), 
      onDelete: null
    ); 
  }
}

class SettingsPage extends StatelessWidget { const SettingsPage({super.key}); @override Widget build(BuildContext context) { final p=Provider.of<SiaProvider>(context); final isDark=Theme.of(context).brightness==Brightness.dark; return ListView(children: [Center(child: Column(children: [CircleAvatar(radius:50, backgroundColor:Colors.white24, child:const Icon(Icons.person,size:50,color:Colors.grey)).animate().scale(),const SizedBox(height:15),Text(p.currentUser!['nama'],style:const TextStyle(fontSize:22,fontWeight:FontWeight.bold)),Text(p.currentUser!['role'],style:const TextStyle(color:Colors.grey))])),const SizedBox(height:30), Card(shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(20)), color:isDark?const Color(0xFF1F2937):Colors.white, elevation:0, child: Column(children: [ListTile(leading:const Icon(Icons.dark_mode), title:const Text("Dark Mode"), trailing:Switch(value:p.isDarkMode, activeColor:const Color(0xFF4F46E5), onChanged:(v)=>p.toggleTheme(v))),const Divider(),ListTile(leading:const Icon(Icons.print),title:const Text("Printer Thermal"),onTap:(){}),const Divider(),ListTile(leading:const Icon(Icons.language),title:const Text("Bahasa"),subtitle:const Text("Indonesia"),onTap:(){})])), const SizedBox(height:20), ElevatedButton(style:ElevatedButton.styleFrom(backgroundColor:Colors.red,foregroundColor:Colors.white,minimumSize:const Size(double.infinity,50),shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(15))),onPressed:(){Provider.of<SiaProvider>(context,listen:false).logout();},child:const Text("KELUAR APLIKASI"))]); }}