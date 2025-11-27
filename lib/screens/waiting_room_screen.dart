import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:waiting_room_app_5/queue_provider.dart';
import 'package:waiting_room_app_5/connectivity_service.dart';
import 'package:waiting_room_app_5/geolocation_service.dart';
import 'package:waiting_room_app_5/location_utils.dart';

class WaitingRoomScreen extends StatefulWidget {
  final String? roomId;
  final String? roomName;

  const WaitingRoomScreen({Key? key, this.roomId, this.roomName}) : super(key: key);

  @override
  State<WaitingRoomScreen> createState() => _WaitingRoomScreenState();
}

class _WaitingRoomScreenState extends State<WaitingRoomScreen> {
  final TextEditingController _nameController = TextEditingController();
  final GeolocationService _geoService = GeolocationService();
  int _selectedPriority = 2; // Par défaut : Normal (2)
  
  Future<String?> _findNearestRoomForClient() async {
    final provider = Provider.of<QueueProvider>(context, listen: false);
    
    // S'assurer que les rooms sont chargées
    if (provider.rooms.isEmpty) {
      await provider.fetchWaitingRooms();
    }
    
    final position = await _geoService.getCurrentPosition();
    if (position == null) return null;
    
    final clientLat = position.latitude;
    final clientLng = position.longitude;
    
    double minDistance = double.infinity;
    String? nearestRoomId;
    
    for (var room in provider.rooms) {
      final roomLat = room['latitude'] as double?;
      final roomLng = room['longitude'] as double?;
      if (roomLat == null || roomLng == null) continue;
      
      final distance = calculateDistance(clientLat, clientLng, roomLat, roomLng);
      if (distance < minDistance) {
        minDistance = distance;
        nearestRoomId = room['id'] as String?;
      }
    }
    
    return nearestRoomId;
  }

  @override
  void initState() {
    super.initState();
    // Load room clients when screen is initialized
    if (widget.roomId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        Provider.of<QueueProvider>(context, listen: false).loadRoomClients(widget.roomId!);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<QueueProvider>(context);
    final connectivityService = context.watch<ConnectivityService>();

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.roomName ?? 'Waiting Room'),
        actions: [
          if (provider.isSyncing)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Center(child: Text('Syncing...')),
            )
        ],
      ),
      body: Column(
        children: [
          // Connectivity banner
          if (!connectivityService.isOnline)
            Container(
              padding: const EdgeInsets.all(8),
              color: Colors.red[800],
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.cloud_off, color: Colors.white, size: 16),
                  SizedBox(width: 8),
                  Text(
                    'Offline Mode - Data will sync when connected.',
                    style: TextStyle(color: Colors.white),
                  ),
                ],
              ),
            ),
          // Add client form
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _nameController,
                        decoration: const InputDecoration(
                          labelText: 'Name',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: DropdownButtonFormField<int>(
                        key: ValueKey(_selectedPriority),
                        value: _selectedPriority,
                        decoration: const InputDecoration(
                          labelText: 'Priorité',
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 1,
                            child: Row(
                              children: [
                                Icon(Icons.priority_high, color: Colors.red, size: 20),
                                SizedBox(width: 8),
                                Text('Urgent'),
                              ],
                            ),
                          ),
                          DropdownMenuItem(
                            value: 2,
                            child: Row(
                              children: [
                                Icon(Icons.remove, color: Colors.grey, size: 20),
                                SizedBox(width: 8),
                                Text('Normal'),
                              ],
                            ),
                          ),
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            setState(() {
                              _selectedPriority = value;
                            });
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      onPressed: () async {
                        final name = _nameController.text.trim();
                        if (name.isEmpty) return;
                        
                        // Stocker le contexte avant les opérations async
                        if (!mounted) return;
                        final messenger = ScaffoldMessenger.of(context);
                        
                        // Trouver le nom de la room la plus proche avant d'ajouter
                        final nearestRoomId = await _findNearestRoomForClient();
                        String? nearestRoomName;
                        if (nearestRoomId != null && mounted) {
                          final rooms = provider.rooms;
                          final room = rooms.firstWhere(
                            (r) => r['id'] == nearestRoomId,
                            orElse: () => <String, dynamic>{},
                          );
                          nearestRoomName = room['name'] as String?;
                        }
                        
                        await provider.addClient(
                          name,
                          priority: _selectedPriority,
                        );
                        
                        // Afficher un message indiquant à quelle room le client a été assigné
                        if (mounted && nearestRoomName != null && nearestRoomId != widget.roomId) {
                          messenger.showSnackBar(
                            SnackBar(
                              content: Text(
                                'Client "$name" assigné à "$nearestRoomName" (room la plus proche)',
                              ),
                              duration: const Duration(seconds: 3),
                              backgroundColor: Colors.blue,
                            ),
                          );
                        }
                        
                        if (mounted) {
                          _nameController.clear();
                          setState(() {
                            _selectedPriority = 2; // Réinitialiser à Normal
                          });
                        }
                      },
                      child: const Text('Add'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          // Clients list
          Expanded(
            child: ListView.builder(
              itemCount: provider.clients.length,
              itemBuilder: (context, index) {
                final c = provider.clients[index];
                final lat = c['lat'];
                final lng = c['lng'];
                final priority = c['priority'] as int? ?? 2;
                final isUrgent = priority == 1;

                return ListTile(
                  leading: isUrgent
                      ? const Icon(Icons.priority_high, color: Colors.red, size: 28)
                      : const Icon(Icons.remove, color: Colors.grey, size: 28),
                  title: Row(
                    children: [
                      Expanded(
                        child: Text(
                          c['name'] ?? 'Unknown',
                          style: TextStyle(
                            fontWeight: isUrgent ? FontWeight.bold : FontWeight.normal,
                          ),
                        ),
                      ),
                      if (isUrgent)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.red[100],
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Text(
                            'URGENT',
                            style: TextStyle(
                              color: Colors.red,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                    ],
                  ),
                  subtitle: Text(
                    lat == null
                        ? '📍 Location not captured'
                        : '📍 ${lat.toStringAsFixed(4)}, ${lng.toStringAsFixed(4)}',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // 🌩️ Sync status icon
                      Icon(
                        c['is_synced'] == 1 ? Icons.cloud_done : Icons.cloud_off,
                        color: c['is_synced'] == 1 ? Colors.green : Colors.grey,
                      ),
                      const SizedBox(width: 8),
                      // 🗑️ Delete icon
                      IconButton(
                        icon: const Icon(Icons.delete, color: Colors.red),
                        onPressed: () async {
                          // Confirm before deleting
                          final confirm = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('Delete client?'),
                              content: Text('Are you sure you want to remove "${c['name']}"?'),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx, false),
                                  child: const Text('Cancel'),
                                ),
                                ElevatedButton(
                                  onPressed: () => Navigator.pop(ctx, true),
                                  style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
                                  child: const Text('Delete'),
                                ),
                              ],
                            ),
                          );

                          if (confirm == true) {
                            await provider.deleteClient(c['id']);
                          }
                        },
                      ),
                    ],
                  ),
                );
              },
            ),
          )
        ],
      ),
    );
  }
}
