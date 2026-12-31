/// The app behind a cgroup made by appd, or null:
/// `…/app-klara.pod-<package_id>-<instance_id>.scope`.
({String packageId, String instanceId})? podOfCgroup(String cgroup) {
  final m = RegExp(r'/app-klara\.pod-(.+)-([0-9a-f]+)\.scope(?:/|$)').firstMatch(cgroup);
  return m == null ? null : (packageId: m[1]!, instanceId: m[2]!);
}
