-- Register a scale label the gate will accept. scripts/scorecard.sh calls this
-- for --register-scale, once, when an extract is created at a scale the gate has
-- not seen. Without the row every build at that label fails closed.
--
-- :label  scale label, already checked by the script for characters
-- :note   why the scale exists, kept with the registration

INSERT INTO reporting.dq_scale (scale_label, note)
VALUES (:'label', nullif(:'note', ''))
ON CONFLICT (scale_label) DO NOTHING;

SELECT 'DQ_SCALE|' || scale_label || '|' || COALESCE(note, '')
FROM reporting.dq_scale
WHERE scale_label = :'label';
