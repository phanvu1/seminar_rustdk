class BranchModel {
  final int branchId;
  final String code;
  final String name;
  final String? address;
  final String? ipSubnet;
  final int memberCount;
  final int deviceCount;

  BranchModel({
    required this.branchId,
    required this.code,
    required this.name,
    this.address,
    this.ipSubnet,
    this.memberCount = 0,
    this.deviceCount = 0,
  });

  factory BranchModel.fromJson(Map<String, dynamic> json) {
    return BranchModel(
      branchId: json['branch_id'] is int
          ? json['branch_id']
          : int.tryParse(json['branch_id'].toString()) ?? 0,
      code: json['code'] ?? '',
      name: json['name'] ?? '',
      address: json['address'],
      ipSubnet: json['ip_subnet'],
      memberCount: json['member_count'] is int
          ? json['member_count']
          : int.tryParse(json['member_count']?.toString() ?? '0') ?? 0,
      deviceCount: json['device_count'] is int
          ? json['device_count']
          : int.tryParse(json['device_count']?.toString() ?? '0') ?? 0,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'branch_id': branchId,
      'code': code,
      'name': name,
      'address': address,
      'ip_subnet': ipSubnet,
    };
  }
}
