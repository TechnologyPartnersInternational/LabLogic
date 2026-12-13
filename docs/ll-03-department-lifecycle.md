# Department catalogue isolation and safe lifecycle (#9, #18, #58)

The former client department queries used a shared cache key and unchecked casts. The revised queries require a matched authenticated profile, partition by user, laboratory and role, explicitly filter laboratory rows, page through counts, and decode JSON analyte groups. Writes require a matched administrator session and explicit laboratory scope; database RLS still provides authoritative authorization.

The previous hard-delete and non-atomic replacement hooks could attempt destructive removal or nullification of staff and analytical department assignments. They now fail closed. Department Management lists inactive as well as active departments and provides deactivate/reactivate instead of hard delete. Template application remains additive and its order lookup is scoped. Deactivation retains existing assignments; it is not an access-revocation mechanism. No database policy or production record is changed. Direct API behavior and full role matrix verification remain separate acceptance requirements.

The new focused tests use synthetic mocked rows and cover cache switching, stale profile refusal, malformed metadata, administrator identity and disabled destructive browser operations. Full frontend CI on the batch is required before integration.
