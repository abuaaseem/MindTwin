import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import 'package:intl/intl.dart';
import '../../core/theme/app_theme.dart';
import '../../models/appointment.dart';
import '../../models/patient.dart';
import '../../services/database_service.dart';
import '../../services/auth_service.dart';

class AppointmentsScreen extends StatefulWidget {
  const AppointmentsScreen({Key? key}) : super(key: key);

  @override
  State<AppointmentsScreen> createState() => _AppointmentsScreenState();
}

class _AppointmentsScreenState extends State<AppointmentsScreen> {
  final DatabaseService _dbService = DatabaseService();
  final AuthService _authService = AuthService();
  List<Appointment> _appointments = [];
  List<Patient> _patients = [];
  bool _isLoading = true;
  String _filterStatus = 'all'; // all, scheduled, completed, cancelled

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    try {
      final therapistId = _authService.currentUserId ?? '';
      final appointments = await _dbService.getAppointments(therapistId, isTherapist: true);
      final patients = await _dbService.getAllPatients();
      
      setState(() {
        _appointments = appointments;
        _patients = patients;
        _isLoading = false;
      });
    } catch (e) {
      debugPrint('Error loading appointments: $e');
      setState(() => _isLoading = false);
    }
  }

  List<Appointment> get _filteredAppointments {
    if (_filterStatus == 'all') return _appointments;
    return _appointments.where((a) => a.status == _filterStatus).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppTheme.cardDark,
        title: const Text('📅 Appointments'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loadData,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                // Filter chips
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  color: AppTheme.backgroundDark,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _buildFilterChip('All', 'all'),
                        const SizedBox(width: 8),
                        _buildFilterChip('Scheduled', 'scheduled'),
                        const SizedBox(width: 8),
                        _buildFilterChip('Completed', 'completed'),
                        const SizedBox(width: 8),
                        _buildFilterChip('Cancelled', 'cancelled'),
                      ],
                    ),
                  ),
                ),
                
                // Appointments list
                Expanded(
                  child: _filteredAppointments.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.event_busy, size: 64, color: Colors.white.withOpacity(0.3)),
                              const SizedBox(height: 16),
                              Text(
                                'No appointments found',
                                style: TextStyle(color: Colors.white.withOpacity(0.6), fontSize: 16),
                              ),
                            ],
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.all(16),
                          itemCount: _filteredAppointments.length,
                          itemBuilder: (context, index) {
                            final appointment = _filteredAppointments[index];
                            return _buildAppointmentCard(appointment);
                          },
                        ),
                ),
              ],
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showCreateAppointmentDialog,
        backgroundColor: AppTheme.primaryIndigo,
        icon: const Icon(Icons.add),
        label: const Text('New Appointment'),
      ),
    );
  }

  Widget _buildFilterChip(String label, String value) {
    final isSelected = _filterStatus == value;
    return GestureDetector(
      onTap: () => setState(() => _filterStatus = value),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? AppTheme.primaryIndigo : AppTheme.cardDark,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? AppTheme.primaryIndigo : Colors.white.withOpacity(0.2),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected ? Colors.white : Colors.white.withOpacity(0.7),
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ),
    );
  }

  Widget _buildAppointmentCard(Appointment appointment) {
    final isPast = appointment.scheduledAt.isBefore(DateTime.now());
    final statusColor = _getStatusColor(appointment.status);
    final typeIcon = _getTypeIcon(appointment.type);

    return Card(
      color: AppTheme.cardDark,
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: () => _showAppointmentDetailsDialog(appointment),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header row
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: statusColor.withOpacity(0.2),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      typeIcon,
                      style: const TextStyle(fontSize: 20),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          appointment.patientName,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _formatAppointmentType(appointment.type),
                          style: TextStyle(
                            color: Colors.white.withOpacity(0.6),
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: statusColor.withOpacity(0.2),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: statusColor, width: 1.5),
                    ),
                    child: Text(
                      appointment.status.toUpperCase(),
                      style: TextStyle(
                        color: statusColor,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              
              // Date and time
              Row(
                children: [
                  Icon(Icons.calendar_today, size: 16, color: Colors.white.withOpacity(0.5)),
                  const SizedBox(width: 8),
                  Text(
                    DateFormat('MMM dd, yyyy • h:mm a').format(appointment.scheduledAt),
                    style: TextStyle(
                      color: isPast ? Colors.orange : Colors.white.withOpacity(0.7),
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Icon(Icons.timer, size: 16, color: Colors.white.withOpacity(0.5)),
                  const SizedBox(width: 4),
                  Text(
                    '${appointment.durationMinutes} min',
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.7),
                      fontSize: 14,
                 ),
                  ),
                ],
              ),
              
              // Virtual indicator
              if (appointment.isVirtual) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(Icons.videocam, size: 16, color: AppTheme.primaryIndigo),
                    const SizedBox(width: 8),
                    Text(
                      'Virtual Session',
                      style: TextStyle(
                        color: AppTheme.primaryIndigo,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ],
              
              // Notes preview
              if (appointment.notes != null && appointment.notes!.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  appointment.notes!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withOpacity(0.5),
                    fontSize: 12,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void _showCreateAppointmentDialog() {
    showDialog(
      context: context,
      builder: (context) => _AppointmentFormDialog(
        patients: _patients,
        therapistId: _authService.currentUserId ?? '',
        onSave: (appointment) async {
          await _dbService.insertAppointment(appointment);
          _loadData();
        },
      ),
    );
  }

  void _showAppointmentDetailsDialog(Appointment appointment) {
    showDialog(
      context: context,
      builder: (context) => _AppointmentDetailsDialog(
        appointment: appointment,
        onUpdate: (updated) async {
          await _dbService.updateAppointment(updated);
          _loadData();
        },
        onDelete: () async {
          await _dbService.deleteAppointment(appointment.id);
          _loadData();
        },
      ),
    );
  }

  Color _getStatusColor(String status) {
    switch (status) {
      case 'scheduled':
        return AppTheme.primaryIndigo;
      case 'completed':
        return AppTheme.safeGreen;
      case 'cancelled':
        return AppTheme.riskRed;
      case 'noshow':
        return AppTheme.warningAmber;
      default:
        return Colors.grey;
    }
  }

  String _getTypeIcon(String type) {
    switch (type) {
      case 'individual':
        return '👤';
      case 'group':
        return '👥';
      case 'initial':
        return '🆕';
      case 'followup':
        return '🔄';
      default:
        return '📋';
    }
  }

  String _formatAppointmentType(String type) {
    switch (type) {
      case 'individual':
        return 'Individual Therapy';
      case 'group':
        return 'Group Therapy';
      case 'initial':
        return 'Initial Consultation';
      case 'followup':
        return 'Follow-up Session';
      default:
        return type;
    }
  }
}

// Dialog for creating appointments
class _AppointmentFormDialog extends StatefulWidget {
  final List<Patient> patients;
  final String therapistId;
  final Function(Appointment) onSave;

  const _AppointmentFormDialog({
    required this.patients,
    required this.therapistId,
    required this.onSave,
  });

  @override
  State<_AppointmentFormDialog> createState() => _AppointmentFormDialogState();
}

class _AppointmentFormDialogState extends State<_AppointmentFormDialog> {
  Patient? _selectedPatient;
  DateTime _selectedDate = DateTime.now();
  TimeOfDay _selectedTime = TimeOfDay.now();
  String _selectedType = 'individual';
  int _durationMinutes = 50;
  bool _isVirtual = false;
  final _notesController = TextEditingController();
  final _meetingLinkController = TextEditingController();

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppTheme.cardDark,
      title: const Text('Schedule Appointment', style: TextStyle(color: Colors.white)),
      content: SingleChildScrollView(
        child: SizedBox(
          width: MediaQuery.of(context).size.width * 0.9,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Patient selection
              const Text('Select Patient', style: TextStyle(color: Colors.white70)),
              const SizedBox(height: 8),
              DropdownButtonFormField<Patient>(
                value: _selectedPatient,
                dropdownColor: AppTheme.backgroundDark,
                decoration: InputDecoration(
                  filled: true,
                  fillColor: AppTheme.backgroundDark,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                ),
                items: widget.patients.map((patient) {
                  return DropdownMenuItem<Patient>(
                    value: patient,
                    child: Text(patient.name, style: const TextStyle(color: Colors.white)),
                  );
                }).toList(),
                onChanged: (patient) => setState(() => _selectedPatient = patient),
              ),
              const SizedBox(height: 16),
              
              // Appointment type
              const Text('Appointment Type', style: TextStyle(color: Colors.white70)),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: _selectedType,
                dropdownColor: AppTheme.backgroundDark,
                decoration: InputDecoration(
                  filled: true,
                  fillColor: AppTheme.backgroundDark,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                ),
                items: const [
                  DropdownMenuItem(value: 'individual', child: Text('👤 Individual Therapy', style: TextStyle(color: Colors.white))),
                  DropdownMenuItem(value: 'group', child: Text('👥 Group Therapy', style: TextStyle(color: Colors.white))),
                  DropdownMenuItem(value: 'initial', child: Text('🆕 Initial Consultation', style: TextStyle(color: Colors.white))),
                  DropdownMenuItem(value: 'followup', child: Text('🔄 Follow-up Session', style: TextStyle(color: Colors.white))),
                ],
                onChanged: (type) => setState(() => _selectedType = type!),
              ),
              const SizedBox(height: 16),
              
              // Date and time
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Date', style: TextStyle(color: Colors.white70)),
                        const SizedBox(height: 8),
                        ElevatedButton.icon(
                          onPressed: () async {
                            final date = await showDatePicker(
                              context: context,
                              initialDate: _selectedDate,
                              firstDate: DateTime.now(),
                              lastDate: DateTime.now().add(const Duration(days: 365)),
                            );
                            if (date != null) setState(() => _selectedDate = date);
                          },
                          icon: const Icon(Icons.calendar_today),
                          label: Text(DateFormat('MMM dd').format(_selectedDate)),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.backgroundDark,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Time', style: TextStyle(color: Colors.white70)),
                        const SizedBox(height: 8),
                        ElevatedButton.icon(
                          onPressed: () async {
                            final time = await showTimePicker(
                              context: context,
                              initialTime: _selectedTime,
                            );
                            if (time != null) setState(() => _selectedTime = time);
                          },
                          icon: const Icon(Icons.access_time),
                          label: Text(_selectedTime.format(context)),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.backgroundDark,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              
              // Duration
              const Text('Duration (minutes)', style: TextStyle(color: Colors.white70)),
              const SizedBox(height: 8),
              Row(
                children: [
                  _buildDurationChip(30),
                  const SizedBox(width: 8),
                  _buildDurationChip(50),
                  const SizedBox(width: 8),
                  _buildDurationChip(60),
                  const SizedBox(width: 8),
                  _buildDurationChip(90),
                ],
              ),
              const SizedBox(height: 16),
              
              // Virtual checkbox
              CheckboxListTile(
                value: _isVirtual,
                onChanged: (value) => setState(() => _isVirtual = value ?? false),
                title: const Text('Virtual Session', style: TextStyle(color: Colors.white)),
                activeColor: AppTheme.primaryIndigo,
                tileColor: AppTheme.backgroundDark,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              
              // Meeting link (if virtual)
              if (_isVirtual) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _meetingLinkController,
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    labelText: 'Meeting Link',
                    labelStyle: const TextStyle(color: Colors.white70),
                    filled: true,
                    fillColor: AppTheme.backgroundDark,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              
              // Notes
              TextField(
                controller: _notesController,
                style: const TextStyle(color: Colors.white),
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: 'Notes (optional)',
                  labelStyle: const TextStyle(color: Colors.white70),
                  filled: true,
                  fillColor: AppTheme.backgroundDark,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _saveAppointment,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppTheme.primaryIndigo,
          ),
          child: const Text('Schedule'),
        ),
      ],
    );
  }

  Widget _buildDurationChip(int minutes) {
    final isSelected = _durationMinutes == minutes;
    return GestureDetector(
      onTap: () => setState(() => _durationMinutes = minutes),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? AppTheme.primaryIndigo : AppTheme.backgroundDark,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? AppTheme.primaryIndigo : Colors.white.withOpacity(0.2),
          ),
        ),
        child: Text(
          '$minutes',
          style: TextStyle(
            color: isSelected ? Colors.white : Colors.white.withOpacity(0.7),
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ),
    );
  }

  void _saveAppointment() {
    if (_selectedPatient == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select a patient')),
      );
      return;
    }

    final scheduledAt = DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day,
      _selectedTime.hour,
      _selectedTime.minute,
    );

    final appointment = Appointment(
      id: const Uuid().v4(),
      patientId: _selectedPatient!.id,
      patientName: _selectedPatient!.name,
      therapistId: widget.therapistId,
      therapistName: 'Therapist', // TODO: Get from auth service
      scheduledAt: scheduledAt,
      durationMinutes: _durationMinutes,
      type: _selectedType,
      status: 'scheduled',
      notes: _notesController.text.trim().isNotEmpty ? _notesController.text.trim() : null,
      meetingLink: _isVirtual && _meetingLinkController.text.trim().isNotEmpty 
          ? _meetingLinkController.text.trim() 
          : null,
      isVirtual: _isVirtual,
      createdAt: DateTime.now(),
    );

    widget.onSave(appointment);
    Navigator.pop(context);
  }
}

// Dialog for viewing and editing appointment details
class _AppointmentDetailsDialog extends StatelessWidget {
  final Appointment appointment;
  final Function(Appointment) onUpdate;
  final VoidCallback onDelete;

  const _AppointmentDetailsDialog({
    required this.appointment,
    required this.onUpdate,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppTheme.cardDark,
      title: Row(
        children: [
          const Text('Appointment Details', style: TextStyle(color: Colors.white)),
          const Spacer(),
          IconButton(
            icon: const Icon(Icons.delete, color: Colors.red),
            onPressed: () {
              Navigator.pop(context);
              onDelete();
            },
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildInfoRow('Patient', appointment.patientName, Icons.person),
            _buildInfoRow('Type', _formatType(appointment.type), Icons.category),
            _buildInfoRow('Date', DateFormat('MMM dd, yyyy').format(appointment.scheduledAt), Icons.calendar_today),
            _buildInfoRow('Time', DateFormat('h:mm a').format(appointment.scheduledAt), Icons.access_time),
            _buildInfoRow('Duration', '${appointment.durationMinutes} minutes', Icons.timer),
            _buildInfoRow('Status', appointment.status.toUpperCase(), Icons.info),
            if (appointment.isVirtual) _buildInfoRow('Virtual', 'Yes', Icons.videocam),
            if (appointment.meetingLink != null) _buildInfoRow('Link', appointment.meetingLink!, Icons.link),
            if (appointment.notes != null) ...[
              const SizedBox(height: 12),
              const Text('Notes:', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Text(appointment.notes!, style: const TextStyle(color: Colors.white)),
            ],
          ],
        ),
      ),
      actions: [
        if (appointment.status == 'scheduled') ...[
          TextButton(
            onPressed: () {
              final updated = appointment.copyWith(status: 'cancelled');
              Navigator.pop(context);
              onUpdate(updated);
            },
            child: const Text('Cancel Appointment', style: TextStyle(color: Colors.orange)),
          ),
          ElevatedButton(
            onPressed: () {
              final updated = appointment.copyWith(status: 'completed', completedAt: DateTime.now());
              Navigator.pop(context);
              onUpdate(updated);
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.safeGreen),
            child: const Text('Mark Complete'),
          ),
        ],
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }

  Widget _buildInfoRow(String label, String value, IconData icon) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Icon(icon, size: 20, color: AppTheme.primaryIndigo),
          const SizedBox(width: 12),
          Text('$label:', style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.bold)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(value, style: const TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  String _formatType(String type) {
    switch (type) {
      case 'individual':
        return 'Individual Therapy';
      case 'group':
        return 'Group Therapy';
      case 'initial':
        return 'Initial Consultation';
      case 'followup':
        return 'Follow-up Session';
      default:
        return type;
    }
  }
}
