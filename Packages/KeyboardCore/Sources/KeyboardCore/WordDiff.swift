/// AI 다듬기 미리 보기에서 바뀐 낱말을 찾는다. 낱말은 공백으로 나눈 덩어리다.
public enum WordDiff {
    /// `result`에서 `original`에 없던(새로 생기거나 바뀐) 낱말의 자리.
    public static func added(from original: String, to result: String) -> [Range<String.Index>] {
        let old = original.split(whereSeparator: \.isWhitespace)
        let new = result.split(whereSeparator: \.isWhitespace)
        return new.difference(from: old).insertions.map { change in
            guard case .insert(let offset, _, _) = change else { preconditionFailure() }
            return new[offset].startIndex..<new[offset].endIndex
        }
    }
}
