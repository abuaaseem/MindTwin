const express = require('express');
const { v4: uuidv4 } = require('uuid');
const DatabaseService = require('../database/Database');
const { authMiddleware } = require('../middleware/auth');

const router = express.Router();
const db = DatabaseService.getInstance();

// Sync patient data (from mobile app)
router.post('/patient-data', authMiddleware, (req, res) => {
  try {
    const database = db.getDB();
    const { 
      daily_logs = [],
      crisis_alerts = [],
      messages = [],
      voice_journals = [],
      patient_profile = {},
      timestamp
    } = req.body;

    // Use transaction for atomic sync
    const transaction = database.transaction(() => {
      // Upsert patient profile
      if (patient_profile && Object.keys(patient_profile).length > 0) {
        const patient = database.prepare(`
          SELECT * FROM patients WHERE user_id = ?
        `).get(req.userId);

        if (patient) {
          database.prepare(`
            UPDATE patients
            SET risk_score = COALESCE(?, risk_score),
                wellbeing_score = COALESCE(?, wellbeing_score),
                current_risk_score = COALESCE(?, current_risk_score),
                last_check_in = COALESCE(?, last_check_in),
                updated_at = CURRENT_TIMESTAMP
            WHERE user_id = ?
          `).run(
            patient_profile.risk_score,
            patient_profile.wellbeing_score,
            patient_profile.current_risk_score,
            patient_profile.last_check_in,
            req.userId
          );
        }
      }

      // Insert daily logs
      const logStmt = database.prepare(`
        INSERT OR REPLACE INTO daily_logs
        (id, patient_id, mood_score, sleep_hours, anxiety_level, wellbeing_score, energy_level, self_report_score, notes, date, timestamp)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      `);

      for (const log of daily_logs) {
        const patientId = database.prepare(
          'SELECT id FROM patients WHERE user_id = ?'
        ).get(req.userId)?.id;

        if (patientId) {
          logStmt.run(
            log.id || uuidv4(),
            patientId,
            log.mood_score,
            log.sleep_hours,
            log.anxiety_level,
            log.wellbeing_score,
            log.energy_level,
            log.self_report_score,
            log.notes,
            log.date,
            log.timestamp
          );
        }
      }

      // Insert crisis alerts
      const alertStmt = database.prepare(`
        INSERT OR REPLACE INTO crisis_alerts
        (id, patient_id, alert_type, severity, description, resolved, timestamp)
        VALUES (?, ?, ?, ?, ?, ?, ?)
      `);

      for (const alert of crisis_alerts) {
        const patientId = database.prepare(
          'SELECT id FROM patients WHERE user_id = ?'
        ).get(req.userId)?.id;

        if (patientId) {
          alertStmt.run(
            alert.id || uuidv4(),
            patientId,
            alert.alert_type,
            alert.severity,
            alert.description,
            alert.resolved ? 1 : 0,
            alert.timestamp
          );
        }
      }
    });

    transaction();

    res.json({
      success: true,
      message: 'Sync completed',
      syncedAt: new Date().toISOString(),
      counts: {
        daily_logs: daily_logs.length,
        crisis_alerts: crisis_alerts.length,
        messages: messages.length
      }
    });
  } catch (error) {
    console.error('Sync error:', error);
    res.status(500).json({ error: error.message });
  }
});

// Get sync data for patient
router.get('/pull', authMiddleware, (req, res) => {
  try {
    const database = db.getDB();
    const since = req.query.since ? new Date(req.query.since) : new Date(Date.now() - 24 * 60 * 60 * 1000); // Default: last 24h

    const patientId = database.prepare(
      'SELECT id FROM patients WHERE user_id = ?'
    ).get(req.userId)?.id;

    if (!patientId) {
      return res.json({
        daily_logs: [],
        crisis_alerts: [],
        messages: [],
        interventions: []
      });
    }

    // Get recent data
    const daily_logs = database.prepare(`
      SELECT * FROM daily_logs 
      WHERE patient_id = ? AND timestamp > ?
      ORDER BY timestamp DESC
    `).all(patientId, since.toISOString());

    const crisis_alerts = database.prepare(`
      SELECT * FROM crisis_alerts 
      WHERE patient_id = ? AND timestamp > ?
      ORDER BY timestamp DESC
    `).all(patientId, since.toISOString());

    const interventions = database.prepare(`
      SELECT * FROM interventions 
      WHERE patient_id = ? AND timestamp > ?
      ORDER BY timestamp DESC
    `).all(patientId, since.toISOString());

    const messages = database.prepare(`
      SELECT m.* FROM messages m
      JOIN conversations c ON m.conversation_id = c.id
      WHERE c.patient_id = ? AND m.timestamp > ?
      ORDER BY m.timestamp DESC
    `).all(patientId, since.toISOString());

    res.json({
      daily_logs,
      crisis_alerts,
      interventions,
      messages,
      pulledAt: new Date().toISOString()
    });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

module.exports = router;
