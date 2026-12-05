import 'package:flutter/material.dart';
import 'ftp.dart';
import 'browser.dart';
import 'local.dart';

class HomeScreen extends StatefulWidget {
  final FtpClient ftp;
  const HomeScreen({super.key, required this.ftp});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int tab = 0;
  final ps4Path = ValueNotifier<String>('/');
  final tick = ValueNotifier<int>(0);

  @override
  void dispose() {
    widget.ftp.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: IndexedStack(index: tab, children: [
          BrowserScreen(ftp: widget.ftp, pathNotifier: ps4Path),
          LocalScreen(ftp: widget.ftp, ps4Path: ps4Path, tick: tick),
        ]),
        bottomNavigationBar: NavigationBar(
          selectedIndex: tab,
          onDestinationSelected: (i) {
            setState(() => tab = i);
            tick.value++;
          },
          destinations: const [
            NavigationDestination(icon: Icon(Icons.videogame_asset), label: 'PS4'),
            NavigationDestination(icon: Icon(Icons.phone_iphone), label: 'Телефон'),
          ],
        ),
      );
}
