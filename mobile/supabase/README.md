# Supabase

The shared schema (`synced_records`, `user_keys`, RLS, quotas) is owned by the
desktop project: `../../cinder-browser/supabase/001_secure_sync.sql`.
Do not copy it here. Add mobile-only migrations under `migrations/`, numbered
from `100_` upwards so they never collide with desktop's `001`..`099`.
