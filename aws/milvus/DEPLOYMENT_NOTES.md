# Milvus Deployment Notes

## StatefulSet Immutable Fields Issue

### Problem
Kubernetes StatefulSets haben immutable (unveränderbare) Felder wie `volumeClaimTemplates`, `serviceName`, und andere spec-Felder. Wenn Terraform versucht, diese Felder zu ändern, schlägt das Deployment mit folgendem Fehler fehl:

```
Error: cannot patch "milvus-etcd" with kind StatefulSet: StatefulSet.apps "milvus-etcd" is invalid: 
spec: Forbidden: updates to statefulset spec for fields other than 'replicas', 'ordinals', 'template', 
'updateStrategy', 'revisionHistoryLimit', 'persistentVolumeClaimRetentionPolicy' and 'minReadySeconds' are forbidden
```

### Lösung
Das Helm-Release ist mit `replace = true` konfiguriert. Dies bedeutet:

- Wenn nicht-änderbare Felder im StatefulSet geändert werden müssen, wird Terraform das gesamte Helm-Release löschen und neu erstellen
- **Wichtig**: PersistentVolumeClaims (PVCs) werden normalerweise **nicht** gelöscht, wenn das Helm-Release gelöscht wird
- Die Daten in etcd sollten erhalten bleiben, da die PVCs mit den bestehenden Volumes neu verbunden werden

### Manuelle Alternative
Falls Sie das automatische Replace-Verhalten vermeiden möchten, können Sie das StatefulSet manuell löschen:

```bash
# Namespace und StatefulSet-Name prüfen
kubectl get statefulsets -n milvus

# StatefulSet löschen (PVCs bleiben erhalten)
kubectl delete statefulset milvus-etcd -n milvus

# Terraform Apply erneut ausführen
tofu apply
```

## StorageClass Configuration

### gp3 StorageClass
Das Modul erstellt automatisch eine `ebs-gp3-sc` StorageClass:
- **Type**: gp3 (AWS EBS)
- **Encryption**: Enabled
- **Volume Binding Mode**: WaitForFirstConsumer
- **Expansion**: Allowed

### gp2 StorageClass Patching
Das automatische Patching der Standard-gp2 StorageClass wurde entfernt, da:
1. Kubernetes erlaubt keine Änderungen am `provisioner` Feld bei bestehenden StorageClasses
2. Server-side apply funktioniert nicht zuverlässig mit StorageClass-Annotationen
3. Es ist nicht kritisch für die Milvus-Funktionalität

**Manuelles Patching** (falls gewünscht):
```bash
kubectl patch storageclass gp2 -p '{"metadata": {"annotations":{"storageclass.kubernetes.io/is-default-class":"false"}}}'
```

## Deployment Checklist

Vor dem Deployment:
- [ ] EKS Cluster ist verfügbar und konfiguriert
- [ ] EBS CSI Driver ist installiert
- [ ] Ausreichende Node-Kapazität für Milvus-Workloads

Nach dem Deployment:
- [ ] StorageClass wurde erstellt: `kubectl get storageclass ebs-gp3-sc`
- [ ] Milvus Pods laufen: `kubectl get pods -n milvus`
- [ ] PVCs wurden gebunden: `kubectl get pvc -n milvus`
- [ ] Services sind verfügbar: `kubectl get svc -n milvus`

## Troubleshooting

### StatefulSet wird nicht aktualisiert
```bash
# Aktuellen Status prüfen
kubectl describe statefulset milvus-etcd -n milvus

# Events prüfen
kubectl get events -n milvus --sort-by='.lastTimestamp'

# Falls nötig, manuell löschen
kubectl delete statefulset milvus-etcd -n milvus --cascade=orphan
```

### PVC Status prüfen
```bash
# Alle PVCs in der Namespace anzeigen
kubectl get pvc -n milvus

# Details eines PVCs
kubectl describe pvc <pvc-name> -n milvus
```

### Helm Release Status
```bash
# Helm Release Status
helm list -n milvus

# Release-Details
helm status milvus -n milvus

# Release-History
helm history milvus -n milvus
```

## Rollback Strategy

Falls das Deployment fehlschlägt:

1. **Helm Rollback**:
   ```bash
   helm rollback milvus -n milvus
   ```

2. **Terraform State prüfen**:
   ```bash
   tofu state list | grep milvus
   ```

3. **Manuelle Bereinigung** (nur im Notfall):
   ```bash
   # VORSICHT: Dies löscht alle Milvus-Ressourcen
   helm uninstall milvus -n milvus
   kubectl delete namespace milvus
   ```

## Best Practices

1. **Backups**: Erstellen Sie regelmäßige Backups der S3-Bucket-Daten
2. **Monitoring**: Überwachen Sie die etcd-Metrics und PVC-Auslastung
3. **Testing**: Testen Sie Änderungen zuerst in einer Sandbox-Umgebung
4. **Documentation**: Dokumentieren Sie alle manuellen Eingriffe
